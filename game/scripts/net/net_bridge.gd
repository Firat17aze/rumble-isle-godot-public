# The network under the live client code (tools/sim/net.ts): Godot's HTTP client and WebSockets
# do the sending and receiving here on the main thread; what they receive waits in an inbox until
# the thread that runs the JavaScript next pumps (sim.net_pump): this node's own _process in the
# lobby, a match job on the worker thread during a match (take_inbox before submit, handle_out
# after collect). The main thread never touches the JavaScript while a job is in flight.
# Refuses the live game's servers: the port talks to a local copy of the server only, for now.
class_name NetBridge
extends Node

const REFUSED := ["fly.dev", "rumbleisle"]

## The server started a match for this player (the session's state is ready to draw).
signal online_match_started

var sim: SimBridge
var sent := 0
var answered := 0
var bytes_in := 0
var messages_in := 0
## Received, not yet given to the JavaScript (JSON strings, as netReply / netSocketEvent take).
var _http_in: Array = []
var _socket_in: Array = []
## Open sockets: id -> {peer, open, queue}.
var _sockets := {}

func _process(_delta: float) -> void:
	_poll_sockets()
	if sim != null and not sim.worker_owned:
		handle_out(sim.net_pump(take_inbox()))

## What arrived since the last pump: {http, sockets} (emptied here).
func take_inbox() -> Dictionary:
	if _http_in.is_empty() and _socket_in.is_empty():
		return {}
	var inbox := {"http": _http_in, "sockets": _socket_in}
	_http_in = []
	_socket_in = []
	return inbox

## What the JavaScript wants sent: {http: requests, sockets: operations, log: trial lines}.
func handle_out(out: Dictionary) -> void:
	if out.is_empty():
		return
	for req in out.get("http", []):
		_send(req)
	for op in out.get("sockets", []):
		_socket_op(op)
	for line in out.get("log", []):
		printerr("[net] " + str(line))
	if str(out.get("match", "")) == "start":
		online_match_started.emit()

## Dev (--net-drop-at): every socket dies at once, as iOS kills one in the background.
func dev_drop() -> void:
	for id in _sockets.keys():
		(_sockets[id].peer as WebSocketPeer).close()
		_socket_in.append(JSON.stringify({"id": id, "type": "close", "code": 1006, "reason": "dropped (dev)"}))
		printerr("[net] socket %d dropped (dev)" % id)
	_sockets.clear()

func open_sockets() -> int:
	return _sockets.size()

func _refused(url: String) -> bool:
	for host in REFUSED:
		if host in url:
			printerr("[net] refused (not a local server): " + url.get_slice("?", 0))
			return true
	return false

# --- HTTP ---------------------------------------------------------------------------------------

func _send(req: Dictionary) -> void:
	var url := str(req.url)
	if _refused(url):
		_http_in.append(JSON.stringify({"id": req.id, "status": 0}))
		return
	var http := HTTPRequest.new()
	http.timeout = 15.0
	add_child(http)
	var headers := PackedStringArray()
	for k in req.headers:
		headers.append("%s: %s" % [k, req.headers[k]])
	var method := HTTPClient.METHOD_GET
	match str(req.method):
		"POST":
			method = HTTPClient.METHOD_POST
		"DELETE":
			method = HTTPClient.METHOD_DELETE
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		answered += 1
		var status := code if result == HTTPRequest.RESULT_SUCCESS else 0
		printerr("[net] %s %s -> %d" % [req.method, url.get_slice("?", 0), status])
		_http_in.append(JSON.stringify({"id": req.id, "status": status, "body": body.get_string_from_utf8()}))
		http.queue_free())
	sent += 1
	if http.request(url, headers, method, str(req.body)) != OK:
		_http_in.append(JSON.stringify({"id": req.id, "status": 0}))
		http.queue_free()

# --- WebSockets (net.ts godotTransport) ---------------------------------------------------------

func _socket_op(op: Dictionary) -> void:
	var id := int(op.id)
	match str(op.op):
		"open":
			if _refused(str(op.url)):
				_socket_in.append(JSON.stringify({"id": id, "type": "close", "code": 1006, "reason": "refused"}))
				return
			var peer := WebSocketPeer.new()
			peer.inbound_buffer_size = 1 << 20
			peer.outbound_buffer_size = 1 << 20
			peer.max_queued_packets = 4096
			var err := peer.connect_to_url(str(op.url))
			if err != OK:
				_socket_in.append(JSON.stringify({"id": id, "type": "close", "code": 1006, "reason": "connect failed %d" % err}))
				return
			_sockets[id] = {"peer": peer, "open": false, "queue": []}
			printerr("[net] socket %d connecting %s" % [id, str(op.url).get_slice("?", 0)])
		"send":
			var s: Dictionary = _sockets.get(id, {})
			if s.is_empty():
				return
			if not s.open:
				s.queue.append(op)
				return
			_socket_send(s.peer, op)
		"close":
			var s: Dictionary = _sockets.get(id, {})
			if not s.is_empty():
				(s.peer as WebSocketPeer).close()

func _socket_send(peer: WebSocketPeer, op: Dictionary) -> void:
	if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return   # (Closing: a browser's socket drops it too.)
	if op.has("text"):
		peer.send_text(str(op.text))
	else:
		peer.send(Marshalls.base64_to_raw(str(op.b64)), WebSocketPeer.WRITE_MODE_BINARY)

func _drain_socket(id: int, peer: WebSocketPeer) -> void:
	while peer.get_available_packet_count() > 0:
		var data := peer.get_packet()
		bytes_in += data.size()
		messages_in += 1
		if peer.was_string_packet():
			_socket_in.append(JSON.stringify({"id": id, "type": "message", "text": data.get_string_from_utf8()}))
		else:
			_socket_in.append(JSON.stringify({"id": id, "type": "message", "b64": Marshalls.raw_to_base64(data)}))

func _poll_sockets() -> void:
	for id in _sockets.keys():
		var s: Dictionary = _sockets[id]
		var peer: WebSocketPeer = s.peer
		peer.poll()
		var state := peer.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			if not s.open:
				s.open = true
				printerr("[net] socket %d open" % id)
				_socket_in.append(JSON.stringify({"id": id, "type": "open"}))
				for op in s.queue:
					_socket_send(peer, op)
				s.queue.clear()
			_drain_socket(id, peer)
		elif state == WebSocketPeer.STATE_CLOSING:
			# The server sends an error JSON (e.g. code "version") and closes in the same burst.
			_drain_socket(id, peer)
		elif state == WebSocketPeer.STATE_CLOSED:
			_drain_socket(id, peer)
			printerr("[net] socket %d closed %d %s (%d messages, %d KB in)" % [id, peer.get_close_code(), peer.get_close_reason(), messages_in, bytes_in / 1024])
			_socket_in.append(JSON.stringify({"id": id, "type": "close", "code": peer.get_close_code(), "reason": peer.get_close_reason()}))
			_sockets.erase(id)

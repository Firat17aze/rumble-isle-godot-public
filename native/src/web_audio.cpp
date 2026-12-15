#include "web_audio.h"

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <AudioToolbox/AudioToolbox.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>

using namespace godot;

#if defined(__APPLE__)
// As js_runtime.cpp: the linker is asked for AudioToolbox from inside this object file, so Godot's
// exported Xcode project links it without a manual step.
__asm__(".linker_option \"-framework\", \"AudioToolbox\"");
#endif

WebAudioMixer *WebAudioMixer::singleton = nullptr;

static constexpr int Q = 128;   // the render quantum, as Web Audio's

// --- Output ---------------------------------------------------------------------------------------

Ref<AudioStreamPlayback> WebAudioStream::_instantiate_playback() const {
	Ref<WebAudioPlayback> p;
	p.instantiate();
	return p;
}

int32_t WebAudioPlayback::_mix(AudioFrame *buffer, float, int32_t frames) {
	if (WebAudioMixer::singleton) {
		WebAudioMixer::singleton->mix(buffer, frames);
	} else {
		for (int i = 0; i < frames; i++) {
			buffer[i].left = buffer[i].right = 0.0f;
		}
	}
	return frames;
}

// --- Buffers --------------------------------------------------------------------------------------

float WebAudioMixer::Buffer::sample(int64_t frame, int ch) const {
	if (parent) {
		return parent->sample(frame + offset, ch);
	}
	if (frame < 0 || frame >= frames) {
		return 0.0f;
	}
	int c = ch < channels ? ch : channels - 1;
	if (!fpcm.empty()) {
		return fpcm[size_t(c) * size_t(frames) + size_t(frame)];
	}
	return pcm[size_t(frame) * size_t(channels) + size_t(c)] * (1.0f / 32768.0f);
}

struct MemoryFile {
	const uint8_t *data;
	int64_t size;
};

static OSStatus read_proc(void *user, SInt64 position, UInt32 count, void *out, UInt32 *actual) {
	MemoryFile *f = static_cast<MemoryFile *>(user);
	if (position >= f->size) {
		*actual = 0;
		return noErr;
	}
	int64_t n = std::min<int64_t>(count, f->size - position);
	std::memcpy(out, f->data + position, size_t(n));
	*actual = UInt32(n);
	return noErr;
}

static SInt64 size_proc(void *user) {
	return static_cast<MemoryFile *>(user)->size;
}

/** Decodes an .m4a (any AudioToolbox format) held in memory to 16-bit interleaved PCM at its own rate. */
static bool decode(const PackedByteArray &bytes, WebAudioMixer::Buffer &out) {
	MemoryFile mf{bytes.ptr(), bytes.size()};
	AudioFileID file = nullptr;
	if (AudioFileOpenWithCallbacks(&mf, read_proc, nullptr, size_proc, nullptr, 0, &file) != noErr) {
		return false;
	}
	ExtAudioFileRef ext = nullptr;
	if (ExtAudioFileWrapAudioFileID(file, false, &ext) != noErr) {
		AudioFileClose(file);
		return false;
	}
	AudioStreamBasicDescription in{};
	UInt32 sz = sizeof(in);
	ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileDataFormat, &sz, &in);
	AudioStreamBasicDescription pcm{};
	pcm.mSampleRate = in.mSampleRate;
	pcm.mFormatID = kAudioFormatLinearPCM;
	pcm.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
	pcm.mChannelsPerFrame = in.mChannelsPerFrame > 0 ? in.mChannelsPerFrame : 1;
	pcm.mBitsPerChannel = 16;
	pcm.mBytesPerFrame = 2 * pcm.mChannelsPerFrame;
	pcm.mFramesPerPacket = 1;
	pcm.mBytesPerPacket = pcm.mBytesPerFrame;
	ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat, sizeof(pcm), &pcm);
	SInt64 total = 0;
	sz = sizeof(total);
	ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileLengthFrames, &sz, &total);
	out.channels = int(pcm.mChannelsPerFrame);
	out.rate = pcm.mSampleRate;
	out.pcm.clear();
	out.pcm.reserve(size_t(std::max<SInt64>(total, 0)) * out.channels + 4096);
	std::vector<int16_t> chunk(4096 * out.channels);
	while (true) {
		AudioBufferList list;
		list.mNumberBuffers = 1;
		list.mBuffers[0].mNumberChannels = pcm.mChannelsPerFrame;
		list.mBuffers[0].mDataByteSize = UInt32(chunk.size() * 2);
		list.mBuffers[0].mData = chunk.data();
		UInt32 frames = 4096;
		if (ExtAudioFileRead(ext, &frames, &list) != noErr || frames == 0) {
			break;
		}
		out.pcm.insert(out.pcm.end(), chunk.begin(), chunk.begin() + frames * out.channels);
	}
	out.pcm.shrink_to_fit();
	out.frames = int64_t(out.pcm.size() / size_t(out.channels));
	ExtAudioFileDispose(ext);
	AudioFileClose(file);
	return out.frames > 0;
}

WebAudioMixer::WebAudioMixer() {
	singleton = this;
	// The context's destination (the shim's node 0, never created by command).
	auto dest = std::make_unique<Node>();
	dest->id = 0;
	dest->kind = 0;
	nodes[0] = std::move(dest);
	decoder = std::thread([this]() { decode_loop(); });
}

WebAudioMixer::~WebAudioMixer() {
	{
		std::lock_guard<std::mutex> l(decode_lock);
		quitting = true;
	}
	decode_wake.notify_all();
	if (decoder.joinable()) {
		decoder.join();
	}
	if (singleton == this) {
		singleton = nullptr;
	}
}

void WebAudioMixer::decode_loop() {
	while (true) {
		std::pair<std::string, std::shared_ptr<Buffer>> job;
		{
			std::unique_lock<std::mutex> l(decode_lock);
			decode_wake.wait(l, [this]() { return quitting || !decode_queue.empty(); });
			if (quitting) {
				return;
			}
			job = decode_queue.front();
			decode_queue.pop_front();
		}
		PackedByteArray bytes = FileAccess::get_file_as_bytes(String::utf8(job.first.c_str()));
		if (bytes.is_empty() || !decode(bytes, *job.second)) {
			UtilityFunctions::push_warning("WebAudio: could not decode ", String::utf8(job.first.c_str()));
			job.second->failed = true;
		} else {
			decoded_bytes += int64_t(job.second->pcm.size() * 2);
		}
		job.second->ready = true;
	}
}

std::shared_ptr<WebAudioMixer::Buffer> WebAudioMixer::file_buffer(const String &path) {
	std::string key(path.utf8().get_data());
	std::lock_guard<std::mutex> l(buffers_lock);
	auto found = files.find(key);
	if (found != files.end()) {
		if (auto alive = found->second.lock()) {
			return alive;
		}
	}
	auto b = std::shared_ptr<Buffer>(new Buffer(), [this](Buffer *gone) {
		decoded_bytes -= int64_t(gone->pcm.size() * 2);
		delete gone;
	});
	files[key] = b;
	{
		std::lock_guard<std::mutex> d(decode_lock);
		decode_queue.emplace_back(key, b);
	}
	decode_wake.notify_one();
	return b;
}

void WebAudioMixer::decode_file(const String &path, int id) {
	auto b = file_buffer(path);
	std::lock_guard<std::mutex> l(buffers_lock);
	buffers[id] = b;
}

PackedFloat64Array WebAudioMixer::buffer_info(int id) {
	PackedFloat64Array out;
	std::shared_ptr<Buffer> b;
	{
		std::lock_guard<std::mutex> l(buffers_lock);
		auto f = buffers.find(id);
		if (f != buffers.end()) {
			b = f->second;
		}
	}
	if (!b || b->failed.load()) {
		out.append(2.0);
		return out;
	}
	if (!b->ready.load()) {
		out.append(0.0);
		return out;
	}
	out.append(1.0);
	out.append(double(b->frames));
	out.append(double(b->channels));
	out.append(b->rate);
	return out;
}

PackedFloat32Array WebAudioMixer::buffer_head(int id, int frames) {
	PackedFloat32Array out;
	std::shared_ptr<Buffer> b;
	{
		std::lock_guard<std::mutex> l(buffers_lock);
		auto f = buffers.find(id);
		if (f != buffers.end()) {
			b = f->second;
		}
	}
	if (!b || !b->ready.load()) {
		return out;
	}
	int n = int(std::min<int64_t>(frames, b->frames));
	out.resize(n);
	for (int i = 0; i < n; i++) {
		out.set(i, b->sample(i, 0));
	}
	return out;
}

int WebAudioMixer::buffer_count() {
	std::lock_guard<std::mutex> l(buffers_lock);
	return int(buffers.size());
}

int WebAudioMixer::node_count() {
	std::lock_guard<std::mutex> l(queue_lock);
	return int(nodes.size());
}

// --- Commands -------------------------------------------------------------------------------------

void WebAudioMixer::submit(const PackedFloat64Array &commands, const PackedStringArray &strings, const PackedFloat32Array &data) {
	Batch b;
	b.commands.assign(commands.ptr(), commands.ptr() + commands.size());
	for (int i = 0; i < strings.size(); i++) {
		b.strings.push_back(strings[i]);
	}
	b.data.assign(data.ptr(), data.ptr() + data.size());
	std::lock_guard<std::mutex> l(queue_lock);
	queue.push_back(std::move(b));
}

PackedInt32Array WebAudioMixer::take_ended() {
	std::lock_guard<std::mutex> l(ended_lock);
	PackedInt32Array out;
	for (int id : ended_ids) {
		out.push_back(id);
	}
	ended_ids.clear();
	return out;
}

WebAudioMixer::Node *WebAudioMixer::node(int id) {
	auto f = nodes.find(id);
	return f == nodes.end() ? nullptr : f->second.get();
}

// Param defaults per kind and index (Web Audio's).
static void param_defaults(int kind, float *v) {
	switch (kind) {
		case 1: v[0] = 1.0f; break;                                   // gain
		case 2: v[0] = 1.0f; v[1] = 0.0f; break;                      // playbackRate, detune
		case 3: v[0] = 440.0f; v[1] = 0.0f; break;                    // frequency, detune
		case 4: v[0] = 350.0f; v[1] = 1.0f; v[2] = 0.0f; v[3] = 0.0f; break; // frequency, Q, gain, detune
		case 5: v[0] = 0.0f; break;                                   // pan
		case 6: v[0] = -24.0f; v[1] = 30.0f; v[2] = 12.0f; v[3] = 0.003f; v[4] = 0.25f; break; // threshold knee ratio attack release
		default: break;
	}
}

void WebAudioMixer::note_late(double when, double now, int op, int kind, int type) {
	if (when >= now || when <= 0.0) {
		return;
	}
	late_count++;
	static int printed = 0;
	if (now - when > 0.1 && printed < 12 && std::getenv("WEBAUDIO_TRACE_LATE")) {
		printed++;
		UtilityFunctions::print("[audio] late op ", op, " node kind ", kind, " type ", type, " by ", (now - when) * 1000.0, " ms");
	}
	int64_t us = int64_t((now - when) * 1e6);
	int64_t prev = late_worst_us.load();
	while (us > prev && !late_worst_us.compare_exchange_weak(prev, us)) {
	}
}

PackedFloat64Array WebAudioMixer::take_late() {
	PackedFloat64Array out;
	out.append(double(late_count.exchange(0)));
	out.append(double(late_worst_us.exchange(0)) / 1000.0);
	return out;
}

// Opcode lengths (tools/sim/webaudio.ts OP), and which fields are times.
static int op_length(int op) {
	static const int len[16] = {1, 3, 4, 4, 7, 4, 4, 5, 3, 3, 4, 3, 6, 5, 2, 2};
	return op >= 0 && op < 16 ? len[op] : 0;
}
static int op_time_field(int op) {
	return op == 4 ? 4 : op == 7 ? 2 : op == 8 ? 2 : op == 6 ? 3 : -1;
}

void WebAudioMixer::apply(const Batch &batch) {
	double now = double(frames_done.load()) / mix_rate;
	// A batch made while the mixer ran on (a slow frame, a busy thread) can be late: its starts and
	// envelopes already in the past would lose their attacks. Its times all move later by how late
	// its earliest start or automation is (up to a quarter second), so each sound plays whole.
	double earliest = 1e30;
	for (size_t j = 0; j < batch.commands.size();) {
		int op = int(batch.commands[j]);
		int len = op_length(op);
		if (len == 0) break;
		if (op == 4 || op == 7) {
			double when = batch.commands[j + op_time_field(op)];
			if (when > 0.0) earliest = std::min(earliest, when);
		}
		j += size_t(len);
	}
	Batch shifted;
	const Batch *use = &batch;
	if (earliest < now) {
		note_late(earliest, now, 0, 0, 0);
		double shift = now - earliest;
		if (shift <= 0.25) {
			shifted.commands = batch.commands;
			shifted.data = batch.data;
			shifted.strings = batch.strings;
			for (size_t j = 0; j < shifted.commands.size();) {
				int op = int(shifted.commands[j]);
				int len = op_length(op);
				if (len == 0) break;
				int f = op_time_field(op);
				if (f > 0 && shifted.commands[j + f] > 0.0) shifted.commands[j + f] += shift;
				j += size_t(len);
			}
			use = &shifted;
		}
	}
	const Batch &b = *use;
	const std::vector<double> &c = b.commands;
	size_t i = 0;
	while (i < c.size()) {
		int op = int(c[i]);
		switch (op) {
			case 1: { // CREATE id kind
				auto n = std::make_unique<Node>();
				n->id = int(c[i + 1]);
				n->kind = int(c[i + 2]);
				float v[5] = {0, 0, 0, 0, 0};
				param_defaults(n->kind, v);
				for (int p = 0; p < 5; p++) {
					n->params[p].value = v[p];
					n->params[p].base_time = now;
				}
				nodes[n->id] = std::move(n);
				i += 3;
				break;
			}
			case 2: { // CONNECT src dst param
				Node *d = node(int(c[i + 2]));
				int p = int(c[i + 3]);
				if (d) {
					std::vector<int> &list = p < 0 ? d->inputs : d->params[p].inputs;
					int s = int(c[i + 1]);
					if (std::find(list.begin(), list.end(), s) == list.end()) {
						list.push_back(s);
					}
				}
				i += 4;
				break;
			}
			case 3: { // DISCONNECT src dst(-1: all) param
				int s = int(c[i + 1]);
				int dst = int(c[i + 2]);
				int p = int(c[i + 3]);
				for (auto &kv : nodes) {
					Node &d = *kv.second;
					if (dst >= 0 && d.id != dst) {
						continue;
					}
					auto drop = [s](std::vector<int> &list) { list.erase(std::remove(list.begin(), list.end(), s), list.end()); };
					if (p < 0 || dst < 0) {
						drop(d.inputs);
						for (Param &pr : d.params) {
							drop(pr.inputs);
						}
					} else {
						drop(d.params[p].inputs);
					}
				}
				i += 4;
				break;
			}
			case 4: { // PARAM_EVENT node param type time value constant
				Node *n = node(int(c[i + 1]));
				if (n) {
					Param &p = n->params[int(c[i + 2])];
					Event e{int(c[i + 3]), c[i + 4], float(c[i + 5]), c[i + 6]};
					// Kept in time order (an event at the same time goes after those already there).
					auto at = std::upper_bound(p.events.begin(), p.events.end(), e.time, [](double t, const Event &x) { return t < x.time; });
					p.events.insert(at, e);
				}
				i += 7;
				break;
			}
			case 5: { // PARAM_VALUE node param value (the value setter)
				Node *n = node(int(c[i + 1]));
				if (n) {
					Param &p = n->params[int(c[i + 2])];
					float v = float(c[i + 3]);
					if (p.events.empty()) {
						p.value = v;
						p.target_mode = false;
						p.base_time = now;
					} else {
						Event e{0, now, v, 0.0};
						auto at = std::upper_bound(p.events.begin(), p.events.end(), e.time, [](double t, const Event &x) { return t < x.time; });
						p.events.insert(at, e);
					}
				}
				i += 4;
				break;
			}
			case 6: { // CANCEL node param time
				Node *n = node(int(c[i + 1]));
				if (n) {
					n->params[int(c[i + 2])].cancel(c[i + 3]);
				}
				i += 4;
				break;
			}
			case 7: { // START node when offset duration
				Node *n = node(int(c[i + 1]));
				if (n) {
					n->start_at = std::max(c[i + 2], 0.0);
					n->offset = c[i + 3];
					n->duration = c[i + 4];
					n->started = true;
				}
				i += 5;
				break;
			}
			case 8: { // STOP node when
				Node *n = node(int(c[i + 1]));
				if (n) {
					n->stop_at = c[i + 2];
				}
				i += 3;
				break;
			}
			case 9: { // SET_BUFFER node buffer
				Node *n = node(int(c[i + 1]));
				if (n) {
					std::lock_guard<std::mutex> l(buffers_lock);
					auto f = buffers.find(int(c[i + 2]));
					n->buffer = f == buffers.end() ? nullptr : f->second;
				}
				i += 3;
				break;
			}
			case 10: { // PROP node prop value
				Node *n = node(int(c[i + 1]));
				if (n) {
					int prop = int(c[i + 2]);
					double v = c[i + 3];
					if (prop == 0) n->loop = v != 0.0;
					else if (prop == 1) n->loop_start = v;
					else if (prop == 2) n->loop_end = v;
					else if (prop == 3) n->wave = int(v);
				}
				i += 4;
				break;
			}
			case 11: { // BUFFER_FILE buffer string
				int id = int(c[i + 1]);
				int s = int(c[i + 2]);
				if (s >= 0 && s < int(b.strings.size())) {
					auto f = file_buffer(b.strings[s]);
					std::lock_guard<std::mutex> l(buffers_lock);
					buffers[id] = f;
				}
				i += 3;
				break;
			}
			case 12: { // BUFFER_DATA buffer channels frames rate offset (planar floats in data)
				auto buf = std::make_shared<Buffer>();
				buf->channels = std::max(1, int(c[i + 2]));
				buf->frames = int64_t(c[i + 3]);
				buf->rate = c[i + 4];
				size_t at = size_t(c[i + 5]);
				size_t count = size_t(buf->channels) * size_t(buf->frames);
				if (at + count <= b.data.size()) {
					buf->fpcm.assign(b.data.begin() + at, b.data.begin() + at + count);
				} else {
					buf->fpcm.assign(count, 0.0f);
				}
				buf->ready = true;
				std::lock_guard<std::mutex> l(buffers_lock);
				buffers[int(c[i + 1])] = buf;
				i += 6;
				break;
			}
			case 13: { // BUFFER_SLICE buffer parent offset frames
				std::lock_guard<std::mutex> l(buffers_lock);
				auto f = buffers.find(int(c[i + 2]));
				if (f != buffers.end()) {
					auto buf = std::make_shared<Buffer>();
					buf->parent = f->second;
					buf->offset = int64_t(c[i + 3]);
					buf->frames = int64_t(c[i + 4]);
					buf->channels = 1;
					buf->ready = true;
					buffers[int(c[i + 1])] = buf;
				}
				i += 5;
				break;
			}
			case 14: { // RELEASE node (the shim's object was collected)
				Node *n = node(int(c[i + 1]));
				if (n) {
					n->released = true;
				}
				i += 2;
				break;
			}
			case 15: { // BUFFER_FREE buffer
				std::lock_guard<std::mutex> l(buffers_lock);
				buffers.erase(int(c[i + 1]));
				i += 2;
				break;
			}
			default:
				UtilityFunctions::push_warning("WebAudio: unknown command ", op);
				return;
		}
	}
}

// --- AudioParam -----------------------------------------------------------------------------------

float WebAudioMixer::Param::at(double t) const {
	float v = value;
	double tprev = base_time;
	bool tmode = target_mode;
	float tgt = target, tfrom = target_from;
	double tstart = target_start, tconst = target_constant;
	auto curve = [&](double when) -> float {
		return tmode ? float(tgt + (tfrom - tgt) * std::exp(-(when - tstart) / std::max(tconst, 1e-6))) : v;
	};
	for (const Event &e : events) {
		if (e.type == 1 || e.type == 2) {
			float from = curve(tprev);
			if (e.time <= t) {
				v = e.value;
				tmode = false;
				tprev = e.time;
				continue;
			}
			double span = e.time - tprev;
			double u = span > 0 ? std::clamp((t - tprev) / span, 0.0, 1.0) : 1.0;
			if (e.type == 1) {
				return float(from + (e.value - from) * u);
			}
			if (from == 0.0f || e.value == 0.0f || (from > 0) != (e.value > 0)) {
				return u < 1.0 ? from : e.value;
			}
			return float(from * std::pow(double(e.value) / from, u));
		}
		if (e.time > t) {
			break;
		}
		if (e.type == 0) {
			v = e.value;
			tmode = false;
		} else if (e.type == 3) {
			tfrom = curve(e.time);
			tgt = e.value;
			tstart = e.time;
			tconst = e.constant;
			tmode = true;
		}
		tprev = e.time;
	}
	return curve(t);
}

void WebAudioMixer::Param::fold(double t) {
	// Events wholly in the past (and not the start of a ramp still running) become the base.
	while (!events.empty() && events.front().time <= t) {
		if (events.size() >= 2 && (events[1].type == 1 || events[1].type == 2) && events[1].time > t) {
			// The front is where a running ramp starts from: fold it, the ramp keeps its start.
		}
		const Event &e = events.front();
		float before = target_mode ? float(target + (target_from - target) * std::exp(-(e.time - target_start) / std::max(target_constant, 1e-6))) : value;
		if (e.type == 3) {
			target_from = before;
			target = e.value;
			target_start = e.time;
			target_constant = e.constant;
			target_mode = true;
		} else {
			value = e.value;
			target_mode = false;
		}
		base_time = e.time;
		events.erase(events.begin());
	}
	// A setTarget ten time constants in is at its target (to float precision): settle it, so the
	// node goes back to one value per quantum.
	if (target_mode && events.empty() && t - target_start > 10.0 * target_constant) {
		value = target;
		target_mode = false;
		base_time = t;
	}
}

void WebAudioMixer::Param::cancel(double t) {
	events.erase(std::remove_if(events.begin(), events.end(), [t](const Event &e) { return e.time >= t; }), events.end());
}

float WebAudioMixer::param_value(Node &n, int index, double t) {
	Param &p = n.params[index];
	float v = p.at(t);
	for (int src : p.inputs) {
		Node *s = node(src);
		if (!s) {
			continue;
		}
		render(*s, t);
		// k-rate: the input's first sample of this quantum.
		v += s->out[0][0];
	}
	return v;
}

// --- Rendering ------------------------------------------------------------------------------------


// The PolyBLEP correction at a waveform's jump (phase 0..1, phase step per sample).
static inline double poly_blep(double t, double dt) {
	if (dt <= 0.0) return 0.0;
	if (t < dt) {
		t /= dt;
		return t + t - t * t - 1.0;
	}
	if (t > 1.0 - dt) {
		t = (t - 1.0) / dt;
		return t * t + t + t + 1.0;
	}
	return 0.0;
}

void WebAudioMixer::render(Node &n, double t0) {
	if (n.rendered_quantum == quantum) {
		return;
	}
	n.rendered_quantum = quantum;
	double dt = 1.0 / mix_rate;
	// Sum the inputs.
	bool any = false;
	bool mono = true;
	float in[2][Q];
	std::memset(in, 0, sizeof(in));
	for (int src : n.inputs) {
		Node *s = node(src);
		if (!s) {
			continue;
		}
		render(*s, t0);
		any = true;
		mono = mono && s->mono;
		for (int k = 0; k < Q; k++) {
			in[0][k] += s->out[0][k];
			in[1][k] += s->out[1][k];
		}
	}
	switch (n.kind) {
		case 0: // destination
		case 1: { // gain (a-rate: per sample while it is automated, else one value for the quantum)
			Param &gp = n.params[0];
			bool automated = n.kind == 1 && (!gp.events.empty() || gp.target_mode || !gp.inputs.empty());
			if (automated) {
				float extra = 0.0f;
				for (int src : gp.inputs) {
					Node *s2 = node(src);
					if (s2) {
						render(*s2, t0);
						extra += s2->out[0][0];
					}
				}
				for (int k = 0; k < Q; k++) {
					float g = gp.at(t0 + k * dt) + extra;
					n.out[0][k] = in[0][k] * g;
					n.out[1][k] = in[1][k] * g;
				}
			} else {
				float g = n.kind == 1 ? gp.value : 1.0f;
				for (int k = 0; k < Q; k++) {
					n.out[0][k] = in[0][k] * g;
					n.out[1][k] = in[1][k] * g;
				}
			}
			n.mono = mono;
			if (n.kind == 1) gp.fold(t0 + Q * dt);
			break;
		}
		case 2: { // buffer source
			std::memset(n.out, 0, sizeof(n.out));
			n.mono = true;
			Buffer *b = n.buffer.get();
			if (!n.started || n.ended || !b || !b->ready.load() || (b->parent && !b->parent->ready.load())) {
				if (n.started && !n.ended && t0 > n.stop_at) {
					n.ended = true;
				}
				break;
			}
			int64_t frames = b->parent ? b->frames : b->frames;
			if (b->parent && frames <= 0) frames = b->parent->frames - b->offset;
			double rate = b->parent ? b->parent->rate : b->rate;
			int channels = b->parent ? b->parent->channels : b->channels;
			n.mono = channels < 2;
			if (n.position == 0.0 && n.offset > 0.0) {
				n.position = n.offset * rate;
				n.offset = 0.0;
			}
			float pr = param_value(n, 0, t0) * float(std::pow(2.0, param_value(n, 1, t0) / 1200.0));
			double step = pr * rate / mix_rate;
			double le = n.loop_end > 0.0 ? n.loop_end * rate : double(frames);
			double ls = n.loop_start * rate;
			double end_time = n.duration >= 0.0 ? n.start_at + n.duration / std::max(1e-6, double(pr)) : 1e30;
			for (int k = 0; k < Q; k++) {
				double t = t0 + k * dt;
				if (t < n.start_at) continue;
				if (t >= n.stop_at || t >= end_time) {
					n.ended = true;
					break;
				}
				if (n.loop && le > ls) {
					while (n.position >= le) n.position -= (le - ls);
				} else if (n.position >= double(frames)) {
					n.ended = true;
					break;
				}
				int64_t f = int64_t(n.position);
				float u = float(n.position - double(f));
				for (int c = 0; c < 2; c++) {
					float a = b->sample(f, c), bb = b->sample(f + 1, c);
					n.out[c][k] = a + (bb - a) * u;
				}
				n.position += step;
			}
			n.params[0].fold(t0);
			n.params[1].fold(t0);
			break;
		}
		case 3: { // oscillator
			std::memset(n.out, 0, sizeof(n.out));
			n.mono = true;
			if (!n.started || n.ended) break;
			float f = param_value(n, 0, t0) * float(std::pow(2.0, param_value(n, 1, t0) / 1200.0));
			double inc = f / mix_rate;
			for (int k = 0; k < Q; k++) {
				double t = t0 + k * dt;
				if (t < n.start_at) continue;
				if (t >= n.stop_at) {
					n.ended = true;
					break;
				}
				double ph = n.position;
				float s;
				// Square and sawtooth band-limited (PolyBLEP), as Web Audio's are (it builds them from
				// their harmonics below Nyquist); a naive edge aliases into a hiss.
				switch (n.wave) {
					case 1: {
						double v = ph < 0.5 ? 1.0 : -1.0;
						v += poly_blep(ph, inc);
						double ph2 = ph + 0.5;
						ph2 -= std::floor(ph2);
						v -= poly_blep(ph2, inc);
						s = float(v);
						break;
					}
					case 2: s = float(2.0 * ph - 1.0 - poly_blep(ph, inc)); break;
					case 3: s = float(ph < 0.5 ? 4.0 * ph - 1.0 : 3.0 - 4.0 * ph); break;
					default: s = float(std::sin(ph * 2.0 * M_PI)); break;
				}
				n.out[0][k] = n.out[1][k] = s;
				n.position += inc;
				n.position -= std::floor(n.position);
			}
			n.params[0].fold(t0);
			n.params[1].fold(t0);
			break;
		}
		case 4: { // biquad (k-rate coefficients, Web Audio's formulas)
			double f0 = std::clamp(double(param_value(n, 0, t0)) * std::pow(2.0, param_value(n, 3, t0) / 1200.0), 1.0, mix_rate * 0.49);
			double q = param_value(n, 1, t0);
			double w0 = 2.0 * M_PI * f0 / mix_rate;
			double cw = std::cos(w0), sw = std::sin(w0);
			double b0, b1, b2, a0, a1, a2;
			if (n.wave == 2) { // bandpass: Q linear, 0 dB peak
				double alpha = sw / (2.0 * std::max(q, 1e-4));
				b0 = alpha; b1 = 0.0; b2 = -alpha;
				a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha;
			} else { // lowpass / highpass: Q in dB
				double alpha = sw / (2.0 * db_to_lin(q));
				if (n.wave == 1) {
					b0 = (1.0 + cw) / 2.0; b1 = -(1.0 + cw); b2 = (1.0 + cw) / 2.0;
				} else {
					b0 = (1.0 - cw) / 2.0; b1 = 1.0 - cw; b2 = (1.0 - cw) / 2.0;
				}
				a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha;
			}
			b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0;
			for (int c = 0; c < 2; c++) {
				for (int k = 0; k < Q; k++) {
					double x = in[c][k];
					double y = b0 * x + n.z1[c];
					n.z1[c] = b1 * x - a1 * y + n.z2[c];
					n.z2[c] = b2 * x - a2 * y;
					n.out[c][k] = float(y);
				}
			}
			n.mono = mono;
			for (int p = 0; p < 4; p++) n.params[p].fold(t0);
			break;
		}
		case 5: { // stereo panner (equal power)
			float pan = std::clamp(param_value(n, 0, t0), -1.0f, 1.0f);
			for (int k = 0; k < Q; k++) {
				if (mono) {
					double x = (pan + 1.0) / 2.0;
					float gl = float(std::cos(x * M_PI / 2.0)), gr = float(std::sin(x * M_PI / 2.0));
					n.out[0][k] = in[0][k] * gl;
					n.out[1][k] = in[0][k] * gr;
				} else {
					double x = pan <= 0 ? pan + 1.0 : pan;
					float gl = float(std::cos(x * M_PI / 2.0)), gr = float(std::sin(x * M_PI / 2.0));
					if (pan <= 0) {
						n.out[0][k] = in[0][k] + in[1][k] * gl;
						n.out[1][k] = in[1][k] * gr;
					} else {
						n.out[0][k] = in[0][k] * gl;
						n.out[1][k] = in[1][k] + in[0][k] * gr;
					}
				}
			}
			n.mono = false;
			n.params[0].fold(t0);
			break;
		}
		case 6: { // compressor (Chrome's static curve, soft knee, makeup gain (1/full-range gain)^0.6)
			double threshold = param_value(n, 0, t0), knee = param_value(n, 1, t0), ratio = std::max(1.0f, param_value(n, 2, t0));
			double attack = std::max(0.0001f, param_value(n, 3, t0)), release = std::max(0.001f, param_value(n, 4, t0));
			n.curve.update(threshold, knee, ratio);
			double makeup = n.curve.makeup;
			double ca = std::exp(-1.0 / (attack * mix_rate)), cr = std::exp(-1.0 / (release * mix_rate));
			size_t pre = size_t(std::lround(0.006 * mix_rate));
			if (n.delay_line[0].size() != pre) {
				n.delay_line[0].assign(pre, 0.0f);
				n.delay_line[1].assign(pre, 0.0f);
				n.delay_at = 0;
			}
			for (int k = 0; k < Q; k++) {
				double peak = std::max(std::fabs(in[0][k]), std::fabs(in[1][k]));
				double x = lin_to_db(peak);
				double reduction = peak > 1e-9 ? x - lin_to_db(n.curve.saturate(peak)) : 0.0; // dB of gain reduction wanted
				double coeff = reduction > n.envelope ? ca : cr;
				n.envelope = reduction + coeff * (n.envelope - reduction);
				double g = db_to_lin(-n.envelope) * makeup;
				float l = n.delay_line[0][n.delay_at], r = n.delay_line[1][n.delay_at];
				n.delay_line[0][n.delay_at] = in[0][k];
				n.delay_line[1][n.delay_at] = in[1][k];
				n.delay_at = (n.delay_at + 1) % pre;
				n.out[0][k] = float(l * g);
				n.out[1][k] = float(r * g);
			}
			n.mono = mono;
			for (int p = 0; p < 5; p++) n.params[p].fold(t0);
			break;
		}
		default:
			std::memset(n.out, 0, sizeof(n.out));
			break;
	}
	(void)any;
}

void WebAudioMixer::collect() {
	// Ended sources are reported once and dropped from every input list; released nodes with
	// nothing playing into them go too (the shim's objects were collected).
	std::vector<int> gone;
	for (auto &kv : nodes) {
		Node &n = *kv.second;
		if ((n.kind == 2 || n.kind == 3) && n.ended && !n.ended_reported) {
			n.ended_reported = true;
			std::lock_guard<std::mutex> l(ended_lock);
			ended_ids.push_back(n.id);
		}
		bool source = n.kind == 2 || n.kind == 3;
		if (n.released && ((source && (n.ended || !n.started)) || (!source && n.inputs.empty()))) {
			gone.push_back(n.id);
		} else if (source && n.ended && n.ended_reported && n.released) {
			gone.push_back(n.id);
		}
	}
	for (int id : gone) {
		nodes.erase(id);
		for (auto &kv : nodes) {
			Node &d = *kv.second;
			d.inputs.erase(std::remove(d.inputs.begin(), d.inputs.end(), id), d.inputs.end());
			for (Param &p : d.params) {
				p.inputs.erase(std::remove(p.inputs.begin(), p.inputs.end(), id), p.inputs.end());
			}
		}
	}
	// An ended source still connected plays nothing: drop it from its outputs' inputs.
	for (auto &kv : nodes) {
		Node &d = *kv.second;
		d.inputs.erase(std::remove_if(d.inputs.begin(), d.inputs.end(), [this](int s) {
			Node *n = node(s);
			return !n || ((n->kind == 2 || n->kind == 3) && n->ended && n->ended_reported);
		}), d.inputs.end());
	}
}

double WebAudioMixer::take_load() {
	int64_t us = mix_usec.exchange(0), fr = mix_frames.exchange(0);
	return fr > 0 ? (double(us) / 1e6) / (double(fr) / mix_rate) : 0.0;
}

void WebAudioMixer::mix(AudioFrame *out, int frames) {
	auto started = std::chrono::steady_clock::now();
	struct Timed {
		WebAudioMixer *m;
		std::chrono::steady_clock::time_point at;
		int frames;
		~Timed() {
			m->mix_usec += std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - at).count();
			m->mix_frames += frames;
		}
	} timed{this, started, frames};
	if (paused.load()) {
		for (int k = 0; k < frames; k++) {
			out[k].left = out[k].right = 0.0f;
		}
		return;
	}
	std::lock_guard<std::mutex> l(queue_lock);
	while (!queue.empty()) {
		apply(queue.front());
		queue.pop_front();
	}
	int done = 0;
	while (done < frames) {
		if (carry_at < Q) {
			int n = std::min(Q - carry_at, frames - done);
			for (int k = 0; k < n; k++) {
				out[done + k].left = carry[0][carry_at + k];
				out[done + k].right = carry[1][carry_at + k];
			}
			carry_at += n;
			done += n;
			continue;
		}
		double t0 = double(frames_done.load()) / mix_rate;
		quantum++;
		// Sources play on whether or not anything still listens (Web Audio's): advance every started
		// one, so a cut-off voice still reaches its end and reports it.
		for (auto &kv : nodes) {
			Node &src = *kv.second;
			if ((src.kind == 2 || src.kind == 3) && src.started && !src.ended) {
				render(src, t0);
			}
		}
		Node *dest = node(0);
		if (dest) {
			render(*dest, t0);
			std::memcpy(carry[0], dest->out[0], sizeof(carry[0]));
			std::memcpy(carry[1], dest->out[1], sizeof(carry[1]));
		} else {
			std::memset(carry, 0, sizeof(carry));
		}
		carry_at = 0;
		frames_done += Q;
	}
	collect();
}

PackedFloat32Array WebAudioMixer::render_offline(int frames) {
	std::vector<AudioFrame> buf(size_t(std::max(frames, 0)));
	for (int at = 0; at < frames; at += 512) {
		mix(buf.data() + at, std::min(512, frames - at));
	}
	PackedFloat32Array out;
	out.resize(int64_t(frames) * 2);
	float *w = out.ptrw();
	for (int i = 0; i < frames; i++) {
		w[2 * i] = buf[i].left;
		w[2 * i + 1] = buf[i].right;
	}
	return out;
}

void WebAudioMixer::_bind_methods() {
	ClassDB::bind_method(D_METHOD("render_offline", "frames"), &WebAudioMixer::render_offline);
	ClassDB::bind_method(D_METHOD("take_load"), &WebAudioMixer::take_load);
	ClassDB::bind_method(D_METHOD("take_late"), &WebAudioMixer::take_late);
	ClassDB::bind_method(D_METHOD("set_paused", "on"), &WebAudioMixer::set_paused);
	ClassDB::bind_method(D_METHOD("submit", "commands", "strings", "data"), &WebAudioMixer::submit);
	ClassDB::bind_method(D_METHOD("take_ended"), &WebAudioMixer::take_ended);
	ClassDB::bind_method(D_METHOD("current_time"), &WebAudioMixer::current_time);
	ClassDB::bind_method(D_METHOD("set_mix_rate", "rate"), &WebAudioMixer::set_mix_rate);
	ClassDB::bind_method(D_METHOD("get_mix_rate"), &WebAudioMixer::get_mix_rate);
	ClassDB::bind_method(D_METHOD("sample_bytes"), &WebAudioMixer::sample_bytes);
	ClassDB::bind_method(D_METHOD("buffer_count"), &WebAudioMixer::buffer_count);
	ClassDB::bind_method(D_METHOD("node_count"), &WebAudioMixer::node_count);
	ClassDB::bind_method(D_METHOD("decode_file", "path", "id"), &WebAudioMixer::decode_file);
	ClassDB::bind_method(D_METHOD("buffer_info", "id"), &WebAudioMixer::buffer_info);
	ClassDB::bind_method(D_METHOD("buffer_head", "id", "frames"), &WebAudioMixer::buffer_head);
}

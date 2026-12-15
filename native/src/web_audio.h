// A small Web Audio engine for the live game's own sound code (upstream src/audio, run in
// JavaScriptCore with tools/sim/webaudio.ts standing in for AudioContext): the shim sends its node
// graph and automation as commands, this renders it on Godot's audio thread.
//
// The subset the live code uses: GainNode, AudioBufferSourceNode (loop, loopStart/End,
// playbackRate, detune), OscillatorNode (sine, square, sawtooth, triangle), BiquadFilterNode
// (lowpass, highpass, bandpass), StereoPannerNode, DynamicsCompressorNode (with Chrome's makeup
// gain), the destination; AudioParam setValueAtTime, linear and exponential ramps, setTargetAtTime,
// cancelScheduledValues; node -> param connections. Samples are decoded once (AudioToolbox) into
// 16-bit memory, the live game's .m4a files read through Godot's FileAccess.
#pragma once

#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback.hpp>
#include <godot_cpp/classes/audio_frame.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <unordered_map>
#include <vector>

namespace godot {

class WebAudioMixer;

static inline double db_to_lin(double db) { return std::pow(10.0, db / 20.0); }
static inline double lin_to_db(double l) { return 20.0 * std::log10(std::max(l, 1e-9)); }

// The compressor's static curve, as Chromium's DynamicsCompressorKernel: linear below the
// threshold, an exponential knee up to threshold + knee (its k chosen so the slope there is
// 1/ratio), then 1/ratio in dB. Makeup gain (1 / curve(1.0))^0.6.
struct CompressorCurve {
	double threshold = 0, knee = 0, ratio = 0;
	double linear_threshold = 0, knee_threshold = 0, knee_threshold_db = 0, y_knee_db = 0, k = 1, slope = 1, makeup = 1;
	double knee_curve(double x) const {
		if (x < linear_threshold) return x;
		return linear_threshold + (1.0 - std::exp(-k * (x - linear_threshold))) / k;
	}
	double saturate(double x) const {
		if (x < knee_threshold) return knee_curve(x);
		double x_db = lin_to_db(x);
		return db_to_lin(y_knee_db + slope * (x_db - knee_threshold_db));
	}
	double slope_at(double x, double kk) {
		if (x < linear_threshold) return 1.0;
		double save = k;
		k = kk;
		double x2 = x * 1.001;
		double y = lin_to_db(knee_curve(x)), y2 = lin_to_db(knee_curve(x2));
		k = save;
		return (y2 - y) / (lin_to_db(x2) - lin_to_db(x));
	}
	void update(double t, double kn, double r) {
		if (t == threshold && kn == knee && r == ratio) return;
		threshold = t;
		knee = kn;
		ratio = r;
		linear_threshold = db_to_lin(t);
		knee_threshold_db = t + kn;
		knee_threshold = db_to_lin(knee_threshold_db);
		slope = 1.0 / r;
		double min_k = 0.1, max_k = 10000.0, kk = 5.0;
		for (int i = 0; i < 15; i++) {
			if (slope_at(knee_threshold, kk) < slope) max_k = kk;
			else min_k = kk;
			kk = std::sqrt(min_k * max_k);
		}
		k = kk;
		y_knee_db = lin_to_db(knee_curve(knee_threshold));
		makeup = std::pow(1.0 / saturate(1.0), 0.6);
	}
};



class WebAudioStream : public AudioStream {
	GDCLASS(WebAudioStream, AudioStream)
protected:
	static void _bind_methods() {}
public:
	Ref<AudioStreamPlayback> _instantiate_playback() const override;
	String _get_stream_name() const override { return "WebAudio"; }
	double _get_length() const override { return 0.0; }
};

class WebAudioPlayback : public AudioStreamPlayback {
	GDCLASS(WebAudioPlayback, AudioStreamPlayback)
	bool active = false;
protected:
	static void _bind_methods() {}
public:
	void _start(double) override { active = true; }
	void _stop() override { active = false; }
	bool _is_playing() const override { return active; }
	int32_t _mix(AudioFrame *buffer, float rate_scale, int32_t frames) override;
};

/** The engine (one per app): commands in from the main or worker thread, sound out on the audio thread. */
class WebAudioMixer : public RefCounted {
	GDCLASS(WebAudioMixer, RefCounted)
protected:
	static void _bind_methods();
public:
	WebAudioMixer();
	~WebAudioMixer();
	static WebAudioMixer *singleton;

	/** The shim's commands (tools/sim/webaudio.ts encodes them), its strings (file paths) and float data (buffers it filled). */
	void submit(const PackedFloat64Array &commands, const PackedStringArray &strings, const PackedFloat32Array &data);
	/** Source nodes that ended since the last call (their onended to fire). */
	PackedInt32Array take_ended();
	/** The audio clock in seconds (AudioContext.currentTime). */
	double current_time() const { return double(frames_done.load()) / mix_rate; }
	void set_mix_rate(double rate) { mix_rate = rate; }
	double get_mix_rate() const { return mix_rate; }
	/** Decoded sample memory (bytes), buffers decoded, nodes alive (for the memory logs). */
	int64_t sample_bytes() const { return decoded_bytes.load(); }
	int buffer_count();
	/** Time spent mixing per second of sound since the last call (0.01 = 1% of one core). */
	double take_load();
	/** The app went to the background: silence, the clock stops (AudioContext.suspend). */
	void set_paused(bool on) { paused = on; }
	std::atomic<bool> paused{false};
	/** [late commands, worst lateness ms] since the last call. */
	PackedFloat64Array take_late();
	int node_count();
	/** decodeAudioData: buffer `id` is the file at `path` (decoded in the background, once per file). */
	void decode_file(const String &path, int id);
	/** [state (0 decoding, 1 ready, 2 failed), frames, channels, rate] */
	PackedFloat64Array buffer_info(int id);
	/** A decoded buffer's first `frames` samples of channel 0. */
	PackedFloat32Array buffer_head(int id, int frames);

	void mix(AudioFrame *out, int frames);
	/** Dev (the sound probe): `frames` rendered now, without the audio server, interleaved stereo. */
	PackedFloat32Array render_offline(int frames);

	struct Buffer {
		std::vector<int16_t> pcm;   // interleaved
		std::vector<float> fpcm;    // or float data the shim filled (noise beds)
		int channels = 1;
		double rate = 44100.0;
		int64_t frames = 0;
		int64_t offset = 0;         // a slice of another buffer (trimmed silence)
		std::shared_ptr<Buffer> parent;
		std::atomic<bool> ready{false};
		std::atomic<bool> failed{false};
		float sample(int64_t frame, int ch) const;
	};

private:
	struct Event {
		int type;      // 0 set, 1 linear, 2 exponential, 3 target
		double time;
		float value;
		double constant;
	};
	struct Param {
		float value = 0.0f;
		std::vector<Event> events;
		std::vector<int> inputs;
		// Folded history: the value and, for a setTarget in progress, its curve.
		bool target_mode = false;
		float target = 0.0f, target_from = 0.0f;
		double target_start = 0.0, target_constant = 1.0, base_time = 0.0;
		float at(double t) const;
		void fold(double t);
		void cancel(double t);
	};
	struct Node {
		int id = 0;
		int kind = 0;   // 0 destination, 1 gain, 2 buffer source, 3 oscillator, 4 biquad, 5 stereo panner, 6 compressor
		std::vector<int> inputs;
		Param params[5];
		// sources
		std::shared_ptr<Buffer> buffer;
		bool loop = false;
		double loop_start = 0.0, loop_end = 0.0;
		double start_at = -1.0, stop_at = 1e30, offset = 0.0, duration = -1.0;
		double position = 0.0;   // source frames (buffer) or phase (oscillator, 0..1)
		bool started = false, ended = false, ended_reported = false;
		int wave = 0;            // oscillator: 0 sine, 1 square, 2 sawtooth, 3 triangle; biquad: 0 lowpass, 1 highpass, 2 bandpass
		// biquad state per channel
		double z1[2] = {0, 0}, z2[2] = {0, 0};
		// compressor
		double envelope = 0.0;
		CompressorCurve curve;
		// Chromium's 6 ms pre-delay: the detector hears the signal before it is output.
		std::vector<float> delay_line[2];
		size_t delay_at = 0;
		// rendering
		int64_t rendered_quantum = -1;
		float out[2][128];
		bool mono = true;
		bool released = false;
	};

	std::mutex queue_lock;
	struct Batch {
		std::vector<double> commands;
		std::vector<String> strings;
		std::vector<float> data;
	};
	std::deque<Batch> queue;
	std::mutex ended_lock;
	std::vector<int> ended_ids;

	std::unordered_map<int, std::unique_ptr<Node>> nodes;
	std::mutex buffers_lock;
	std::unordered_map<int, std::shared_ptr<Buffer>> buffers;
	// Decoded files by path, shared while any buffer id still holds them (a clip evicted by the
	// sound code is freed here once its JS object is collected).
	std::unordered_map<std::string, std::weak_ptr<Buffer>> files;

	std::atomic<int64_t> frames_done{0};
	std::atomic<int64_t> decoded_bytes{0};
	std::atomic<int64_t> mix_usec{0};
	// Commands that arrived after the time they were for (a start or an automation event in the
	// past): how many and the worst, since the last take_late().
	std::atomic<int64_t> late_count{0};
	std::atomic<int64_t> late_worst_us{0};
	// The rest of a quantum rendered for a call that asked for fewer frames than it holds.
	float carry[2][128];
	int carry_at = 128;
	std::atomic<int64_t> mix_frames{0};
	double mix_rate = 44100.0;
	int64_t quantum = 0;

	// background decoding
	std::thread decoder;
	std::mutex decode_lock;
	std::condition_variable decode_wake;
	std::deque<std::pair<std::string, std::shared_ptr<Buffer>>> decode_queue;
	bool quitting = false;
	void decode_loop();
	std::shared_ptr<Buffer> file_buffer(const String &path);

	void apply(const Batch &batch);
	void note_late(double when, double now, int op, int kind, int type);
	Node *node(int id);
	void render(Node &n, double t0);
	void collect();
	float param_value(Node &n, int index, double t);
};

} // namespace godot

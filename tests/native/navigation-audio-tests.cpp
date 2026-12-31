#include "NavigationMixer.h"
#include <chrono>
#include <fstream>
#include <iostream>
#include <thread>

using namespace bg3se::navigation::audio;
using namespace std::chrono_literals;

static void Check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

static void CheckMixer() {
    Mixer mixer;
    Voice cue;
    cue.Sound = std::make_shared<Clip>();
    cue.Sound->Samples = {.1f,.2f,.3f,.4f};
    cue.Sound->SampleRate = Rate;
    cue.Gain = 1; cue.Pan = -1; cue.Loop = true;
    float pcm[16]{};
    auto generation = mixer.Renew(true, 100);
    Check(mixer.Submit(0, cue, 100), "queue loop");
    mixer.Render(pcm, 3, 110);
    Check(pcm[0] == .1f && pcm[1] == 0 && pcm[4] == .3f, "stereo pan");
    cue.Gain = .5f;
    mixer.Submit(0, cue, 120);
    mixer.Render(pcm, 7, 130);
    Check(pcm[0] == .2f && pcm[2] == .05f && pcm[12] == .1f, "gain update keeps loop position");

    mixer.Render(pcm, 8, 600);
    Check(std::all_of(std::begin(pcm), std::end(pcm), [](float x){ return x == 0; }), "deadline silences");
    Check(mixer.Renew(true, 780) != generation && mixer.Expiries() == 1, "watchdog invalidates Lua cache");
    mixer.Render(pcm, 2, 781);
    Check(pcm[0] == 0, "renewal alone never revives old voices");
    mixer.Submit(0, cue, 782);
    mixer.Render(pcm, 2, 783);
    Check(pcm[0] != 0, "loop restored after timeout");

    cue.Loop = false;
    mixer.Submit(Mixer::Shot, cue, 784);
    mixer.Renew(false, 785);
    Check(!mixer.Submit(Mixer::Shot, cue, 786), "reject when unfocused");
    mixer.Renew(true, 787);
    mixer.Render(pcm, 2, 788);
    Check(pcm[0] == 0, "stop cancels queued and playing cues even between callbacks");
    mixer.Submit(Mixer::Shot, cue, 789);
    mixer.Render(pcm, 8, 790);
    Check(pcm[0] == .05f && pcm[6] == .2f && pcm[8] == 0, "one-shot ends within callback");
    mixer.Submit(Mixer::Shot, cue, 791);
    mixer.Invalidate();
    mixer.Render(pcm, 1, 792);
    Check(pcm[0] == 0, "device reset discards stale commands");
    for (int i = 0; i < 128; ++i) Check(mixer.Submit(Mixer::Shot, cue, 793), "queue capacity");
    Check(!mixer.Submit(0, cue, 794) && mixer.Dropped() == 1, "full queue reports failure");
    mixer.Render(pcm, 8, 795);
    Check(pcm[0] == .95f && pcm[1] == 0, "bounded output");
    Check(mixer.Dropped() == 105, "24 voice limit counts evictions separately from accepted cues");
    Check(mixer.Submit(Mixer::Shot, cue, 796), "space reclaimed");
    mixer.Renew(true, 1100);
    mixer.Render(pcm, 8, 1300);
    Check(pcm[0] == 0 && mixer.Dropped() == 106, "stale cue dropped after slow open");
}

// The test target compiles only miniaudio's null backend. No hardware or game required.
static void CheckDevice(const char* path) {
    std::ifstream file(path, std::ios::binary);
    std::string wav((std::istreambuf_iterator<char>(file)), {});
    for (int i = 0; i < 2; ++i) {
        auto count = GetDiagnostics().Callbacks;
        Renew(true);
        Check(Play(wav, .5f, 0, 1) && Loop(0, wav, .3f, -1, 1), "submit WAVs");
        Check(!Tone(8, 440, .5f, 0) && !Loop(-1, wav, 1, 0, 1), "slot bounds");
        auto limit = std::chrono::steady_clock::now() + 3s;
        while ((!Running() || GetDiagnostics().Callbacks < count + 3) && std::chrono::steady_clock::now() < limit) {
            Renew(true);
            std::this_thread::sleep_for(10ms);
        }
        auto status = GetDiagnostics();
        Check(Running() && !Error() && status.Callbacks >= count + 3, "miniaudio callback running");
        Check(!status.Backend.empty() && status.Rate && status.Period, "device diagnostics");
        Stop();
        Check(!Play(wav, .5f, 0, 1), "stopped device rejects playback");
        Shutdown();
        Check(!Running(), "shutdown joins worker");
    }
}

int main(int argc, char** argv) {
    try {
        Check(argc == 2, "expected WAV path");
        CheckMixer();
        CheckDevice(argv[1]);
        std::cout << "Navigation mixer, reset, miniaudio null playback and shutdown passed\n";
    } catch (std::exception const& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}

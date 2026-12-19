//----------------------------------------------------------------------
// File    : tests/sim_main.cpp
// Purpose : Verilator simulation entry point with optional waveform dump.
//           Replaces Verilator's generated main so that tracing is
//           explicitly controlled by this project.
// Notes   : Build selects the format with -DAXIVIP_WAVE_FST or
//           -DAXIVIP_WAVE_VCD. Without either macro no trace object is
//           created. AXIVIP_WAVE_FILE overrides the dump path; the
//           default is build/dump.fst (FST) or build/dump.vcd (VCD).
//----------------------------------------------------------------------

#include <cstdio>
#include <cstdlib>
#include <memory>

#include "verilated.h"
#include "Vtbench_top.h"

#if defined(AXIVIP_WAVE_FST)
#include "verilated_fst_c.h"
#define AXIVIP_WAVE_DEFAULT "build/dump.fst"
#elif defined(AXIVIP_WAVE_VCD)
#include "verilated_vcd_c.h"
#define AXIVIP_WAVE_DEFAULT "build/dump.vcd"
#endif

int main(int argc, char** argv) {
    // Setup context, defaults, and parse command line
    Verilated::debug(0);
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->threads(1);
    // Tracing must be enabled before the model is constructed.
    Verilated::traceEverOn(true);
    contextp->commandArgs(argc, argv);

    // Construct the Verilated model
    const std::unique_ptr<Vtbench_top> topp{new Vtbench_top{contextp.get(), ""}};

#if defined(AXIVIP_WAVE_FST) || defined(AXIVIP_WAVE_VCD)
    const char* wave_env = std::getenv("AXIVIP_WAVE_FILE");
    const char* wave_path = (wave_env != nullptr && wave_env[0] != '\0')
                                ? wave_env
                                : AXIVIP_WAVE_DEFAULT;
#if defined(AXIVIP_WAVE_FST)
    VerilatedFstC* tfp = new VerilatedFstC;
#else
    VerilatedVcdC* tfp = new VerilatedVcdC;
#endif
    topp->trace(tfp, 99);  // Trace 99 levels of hierarchy
    tfp->open(wave_path);
    if (!tfp->isOpen()) {
        std::fprintf(stderr, "AXIVIP_WAVE_WARNING: could not open waveform file '%s'\n",
                     wave_path);
        delete tfp;
        tfp = nullptr;
    } else {
        std::printf("AXIVIP_WAVE_FILE=%s\n", wave_path);
    }
#endif

    // Simulate until $finish
    while (VL_LIKELY(!contextp->gotFinish())) {
        topp->eval();
#if defined(AXIVIP_WAVE_FST) || defined(AXIVIP_WAVE_VCD)
        if (tfp != nullptr) tfp->dump(contextp->time());
#endif
        // Advance time to the next scheduled event. Ticks with no events
        // cannot change any traced signal, so skipping them keeps waveform
        // dumping cheap without altering simulation results.
        if (!topp->eventsPending()) break;
        contextp->time(topp->nextTimeSlot());
    }

    if (VL_LIKELY(!contextp->gotFinish())) {
        VL_DEBUG_IF(VL_PRINTF("+ Exiting without $finish; no events left\n"););
    }

    // Execute 'final' processes
    topp->final();

#if defined(AXIVIP_WAVE_FST) || defined(AXIVIP_WAVE_VCD)
    if (tfp != nullptr) {
        tfp->close();
        delete tfp;
    }
#endif

    // Print statistical summary report
    contextp->statsPrintSummary();

    return 0;
}

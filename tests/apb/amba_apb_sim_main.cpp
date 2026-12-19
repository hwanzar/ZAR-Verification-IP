//----------------------------------------------------------------------
// File    : tests/apb/amba_apb_sim_main.cpp
// Purpose : Verilator simulation entry point for APB4 VIP tests with
//           optional FST/VCD waveform dumping.
//----------------------------------------------------------------------
#include <cstdio>
#include <cstdlib>
#include <memory>

#include "verilated.h"
#include "Vamba_apb_tb_top.h"

#if defined(ZARVIP_WAVE_FST)
#include "verilated_fst_c.h"
#define ZARVIP_WAVE_DEFAULT "build/apb/dump.fst"
#elif defined(ZARVIP_WAVE_VCD)
#include "verilated_vcd_c.h"
#define ZARVIP_WAVE_DEFAULT "build/apb/dump.vcd"
#endif

int main(int argc, char** argv) {
    Verilated::debug(0);
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->threads(1);
    Verilated::traceEverOn(true);
    contextp->commandArgs(argc, argv);

    const std::unique_ptr<Vamba_apb_tb_top> topp{new Vamba_apb_tb_top{contextp.get(), ""}};

#if defined(ZARVIP_WAVE_FST) || defined(ZARVIP_WAVE_VCD)
    const char* wave_env = std::getenv("ZARVIP_WAVE_FILE");
    const char* wave_path = (wave_env != nullptr && wave_env[0] != '\0')
                                ? wave_env
                                : ZARVIP_WAVE_DEFAULT;
#if defined(ZARVIP_WAVE_FST)
    VerilatedFstC* tfp = new VerilatedFstC;
#else
    VerilatedVcdC* tfp = new VerilatedVcdC;
#endif
    topp->trace(tfp, 99);
    tfp->open(wave_path);
    if (!tfp->isOpen()) {
        std::fprintf(stderr, "ZARVIP_WAVE_WARNING: could not open waveform file '%s'\n",
                     wave_path);
        delete tfp;
        tfp = nullptr;
    } else {
        std::printf("ZARVIP_WAVE_FILE=%s\n", wave_path);
    }
#endif

    while (VL_LIKELY(!contextp->gotFinish())) {
        topp->eval();
#if defined(ZARVIP_WAVE_FST) || defined(ZARVIP_WAVE_VCD)
        if (tfp != nullptr) tfp->dump(contextp->time());
#endif
        if (!topp->eventsPending()) break;
        contextp->time(topp->nextTimeSlot());
    }

    topp->final();

#if defined(ZARVIP_WAVE_FST) || defined(ZARVIP_WAVE_VCD)
    if (tfp != nullptr) {
        tfp->close();
        delete tfp;
    }
#endif

    contextp->statsPrintSummary();
    return 0;
}

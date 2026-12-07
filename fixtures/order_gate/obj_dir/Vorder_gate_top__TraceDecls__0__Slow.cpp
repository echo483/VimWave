// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Tracing declarations
#include "verilated_fst_c.h"


void Vorder_gate_top___024root__traceDeclTypesSub0(VerilatedFst* tracep) {
    {
        const char* __VenumItemNames[]
        = {"ST_ARMED", "ST_ACTIVE", "ST_BACKPRESSURE", 
                                "ST_HALTED"};
        const char* __VenumItemValues[]
        = {"0", "1", "10", "11"};
        tracep->declDTypeEnum(1, "risk_lane.lane_state_t", 4, 2, __VenumItemNames, __VenumItemValues);
    }
    {
        const char* __VenumItemNames[]
        = {"ST_ARMED", "ST_ACTIVE", "ST_BACKPRESSURE", 
                                "ST_HALTED"};
        const char* __VenumItemValues[]
        = {"0", "1", "10", "11"};
        tracep->declDTypeEnum(2, "risk_lane.lane_state_t", 4, 2, __VenumItemNames, __VenumItemValues);
    }
}

void Vorder_gate_top___024root__trace_decl_types(VerilatedFst* tracep) {
    Vorder_gate_top___024root__traceDeclTypesSub0(tracep);
}

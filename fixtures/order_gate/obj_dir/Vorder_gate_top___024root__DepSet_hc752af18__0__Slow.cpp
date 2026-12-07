// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Design implementation internals
// See Vorder_gate_top.h for the primary calling header

#include "Vorder_gate_top__pch.h"
#include "Vorder_gate_top___024root.h"

VL_ATTR_COLD void Vorder_gate_top___024root___eval_static(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_static\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
}

VL_ATTR_COLD void Vorder_gate_top___024root___eval_initial(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_initial\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    vlSelfRef.__Vtrigprevexpr___TOP__clk__0 = vlSelfRef.clk;
    vlSelfRef.__Vtrigprevexpr___TOP__rst_n__0 = vlSelfRef.rst_n;
}

VL_ATTR_COLD void Vorder_gate_top___024root___eval_final(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_final\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
}

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__stl(Vorder_gate_top___024root* vlSelf);
#endif  // VL_DEBUG
VL_ATTR_COLD bool Vorder_gate_top___024root___eval_phase__stl(Vorder_gate_top___024root* vlSelf);

VL_ATTR_COLD void Vorder_gate_top___024root___eval_settle(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_settle\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    IData/*31:0*/ __VstlIterCount;
    CData/*0:0*/ __VstlContinue;
    // Body
    __VstlIterCount = 0U;
    vlSelfRef.__VstlFirstIteration = 1U;
    __VstlContinue = 1U;
    while (__VstlContinue) {
        if (VL_UNLIKELY((0x64U < __VstlIterCount))) {
#ifdef VL_DEBUG
            Vorder_gate_top___024root___dump_triggers__stl(vlSelf);
#endif
            VL_FATAL_MT("order_gate_top.sv", 6, "", "Settle region did not converge.");
        }
        __VstlIterCount = ((IData)(1U) + __VstlIterCount);
        __VstlContinue = 0U;
        if (Vorder_gate_top___024root___eval_phase__stl(vlSelf)) {
            __VstlContinue = 1U;
        }
        vlSelfRef.__VstlFirstIteration = 0U;
    }
}

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__stl(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___dump_triggers__stl\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1U & (~ vlSelfRef.__VstlTriggered.any()))) {
        VL_DBG_MSGF("         No triggers active\n");
    }
    if ((1ULL & vlSelfRef.__VstlTriggered.word(0U))) {
        VL_DBG_MSGF("         'stl' region trigger index 0 is active: Internal 'stl' trigger - first iteration\n");
    }
}
#endif  // VL_DEBUG

void Vorder_gate_top___024root___ico_sequent__TOP__0(Vorder_gate_top___024root* vlSelf);
VL_ATTR_COLD void Vorder_gate_top___024root____Vm_traceActivitySetAll(Vorder_gate_top___024root* vlSelf);

VL_ATTR_COLD void Vorder_gate_top___024root___eval_stl(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_stl\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1ULL & vlSelfRef.__VstlTriggered.word(0U))) {
        Vorder_gate_top___024root___ico_sequent__TOP__0(vlSelf);
        Vorder_gate_top___024root____Vm_traceActivitySetAll(vlSelf);
    }
}

VL_ATTR_COLD void Vorder_gate_top___024root___eval_triggers__stl(Vorder_gate_top___024root* vlSelf);

VL_ATTR_COLD bool Vorder_gate_top___024root___eval_phase__stl(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_phase__stl\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    CData/*0:0*/ __VstlExecute;
    // Body
    Vorder_gate_top___024root___eval_triggers__stl(vlSelf);
    __VstlExecute = vlSelfRef.__VstlTriggered.any();
    if (__VstlExecute) {
        Vorder_gate_top___024root___eval_stl(vlSelf);
    }
    return (__VstlExecute);
}

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__ico(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___dump_triggers__ico\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1U & (~ vlSelfRef.__VicoTriggered.any()))) {
        VL_DBG_MSGF("         No triggers active\n");
    }
    if ((1ULL & vlSelfRef.__VicoTriggered.word(0U))) {
        VL_DBG_MSGF("         'ico' region trigger index 0 is active: Internal 'ico' trigger - first iteration\n");
    }
}
#endif  // VL_DEBUG

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__act(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___dump_triggers__act\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1U & (~ vlSelfRef.__VactTriggered.any()))) {
        VL_DBG_MSGF("         No triggers active\n");
    }
    if ((1ULL & vlSelfRef.__VactTriggered.word(0U))) {
        VL_DBG_MSGF("         'act' region trigger index 0 is active: @(posedge clk)\n");
    }
    if ((2ULL & vlSelfRef.__VactTriggered.word(0U))) {
        VL_DBG_MSGF("         'act' region trigger index 1 is active: @(negedge rst_n)\n");
    }
}
#endif  // VL_DEBUG

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__nba(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___dump_triggers__nba\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1U & (~ vlSelfRef.__VnbaTriggered.any()))) {
        VL_DBG_MSGF("         No triggers active\n");
    }
    if ((1ULL & vlSelfRef.__VnbaTriggered.word(0U))) {
        VL_DBG_MSGF("         'nba' region trigger index 0 is active: @(posedge clk)\n");
    }
    if ((2ULL & vlSelfRef.__VnbaTriggered.word(0U))) {
        VL_DBG_MSGF("         'nba' region trigger index 1 is active: @(negedge rst_n)\n");
    }
}
#endif  // VL_DEBUG

VL_ATTR_COLD void Vorder_gate_top___024root____Vm_traceActivitySetAll(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root____Vm_traceActivitySetAll\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    vlSelfRef.__Vm_traceActivity[0U] = 1U;
    vlSelfRef.__Vm_traceActivity[1U] = 1U;
    vlSelfRef.__Vm_traceActivity[2U] = 1U;
}

VL_ATTR_COLD void Vorder_gate_top___024root___ctor_var_reset(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___ctor_var_reset\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    vlSelf->clk = VL_RAND_RESET_I(1);
    vlSelf->rst_n = VL_RAND_RESET_I(1);
    vlSelf->kill_switch = VL_RAND_RESET_I(1);
    vlSelf->cfg_min_price = VL_RAND_RESET_I(32);
    vlSelf->cfg_max_price = VL_RAND_RESET_I(32);
    vlSelf->cfg_max_pos = VL_RAND_RESET_I(16);
    vlSelf->bid_s_valid = VL_RAND_RESET_I(1);
    vlSelf->bid_s_ready = VL_RAND_RESET_I(1);
    vlSelf->bid_order_id = VL_RAND_RESET_I(16);
    vlSelf->bid_price = VL_RAND_RESET_I(32);
    vlSelf->bid_qty = VL_RAND_RESET_I(16);
    vlSelf->bid_m_valid = VL_RAND_RESET_I(1);
    vlSelf->bid_m_ready = VL_RAND_RESET_I(1);
    vlSelf->bid_m_accept = VL_RAND_RESET_I(1);
    vlSelf->bid_m_reject_code = VL_RAND_RESET_I(3);
    vlSelf->bid_cur_pos = VL_RAND_RESET_I(16);
    vlSelf->ask_s_valid = VL_RAND_RESET_I(1);
    vlSelf->ask_s_ready = VL_RAND_RESET_I(1);
    vlSelf->ask_order_id = VL_RAND_RESET_I(16);
    vlSelf->ask_price = VL_RAND_RESET_I(32);
    vlSelf->ask_qty = VL_RAND_RESET_I(16);
    vlSelf->ask_m_valid = VL_RAND_RESET_I(1);
    vlSelf->ask_m_ready = VL_RAND_RESET_I(1);
    vlSelf->ask_m_accept = VL_RAND_RESET_I(1);
    vlSelf->ask_m_reject_code = VL_RAND_RESET_I(3);
    vlSelf->ask_cur_pos = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__tick_seq = VL_RAND_RESET_I(32);
    vlSelf->order_gate_top__DOT__bid_m_order_id_unused = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__bid_m_price_unused = VL_RAND_RESET_I(32);
    vlSelf->order_gate_top__DOT__bid_m_qty_unused = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__ask_m_order_id_unused = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__ask_m_price_unused = VL_RAND_RESET_I(32);
    vlSelf->order_gate_top__DOT__ask_m_qty_unused = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__lane_state = VL_RAND_RESET_I(2);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__s1_valid = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__s1_order_id = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__s1_price = VL_RAND_RESET_I(32);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__s1_qty = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code = VL_RAND_RESET_I(3);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__pipe_stall = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__bad_collar = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code = VL_RAND_RESET_I(3);
    vlSelf->order_gate_top__DOT__u_bid_lane__DOT__proj_pos = VL_RAND_RESET_I(17);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__lane_state = VL_RAND_RESET_I(2);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__s1_valid = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__s1_order_id = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__s1_price = VL_RAND_RESET_I(32);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__s1_qty = VL_RAND_RESET_I(16);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code = VL_RAND_RESET_I(3);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__pipe_stall = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__bad_collar = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim = VL_RAND_RESET_I(1);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code = VL_RAND_RESET_I(3);
    vlSelf->order_gate_top__DOT__u_ask_lane__DOT__proj_pos = VL_RAND_RESET_I(17);
    vlSelf->__Vtrigprevexpr___TOP__clk__0 = VL_RAND_RESET_I(1);
    vlSelf->__Vtrigprevexpr___TOP__rst_n__0 = VL_RAND_RESET_I(1);
    for (int __Vi0 = 0; __Vi0 < 3; ++__Vi0) {
        vlSelf->__Vm_traceActivity[__Vi0] = 0;
    }
}

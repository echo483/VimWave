// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Design implementation internals
// See Vorder_gate_top.h for the primary calling header

#include "Vorder_gate_top__pch.h"
#include "Vorder_gate_top___024root.h"

void Vorder_gate_top___024root___ico_sequent__TOP__0(Vorder_gate_top___024root* vlSelf);

void Vorder_gate_top___024root___eval_ico(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_ico\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((1ULL & vlSelfRef.__VicoTriggered.word(0U))) {
        Vorder_gate_top___024root___ico_sequent__TOP__0(vlSelf);
        vlSelfRef.__Vm_traceActivity[1U] = 1U;
    }
}

VL_INLINE_OPT void Vorder_gate_top___024root___ico_sequent__TOP__0(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___ico_sequent__TOP__0\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall 
        = ((~ (IData)(vlSelfRef.bid_m_ready)) & (IData)(vlSelfRef.bid_m_valid));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall 
        = ((~ (IData)(vlSelfRef.ask_m_ready)) & (IData)(vlSelfRef.ask_m_valid));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_collar 
        = ((vlSelfRef.bid_price < vlSelfRef.cfg_min_price) 
           | (vlSelfRef.bid_price > vlSelfRef.cfg_max_price));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty 
        = (0U == (IData)(vlSelfRef.bid_qty));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__proj_pos 
        = (0x1ffffU & ((IData)(vlSelfRef.bid_cur_pos) 
                       + (IData)(vlSelfRef.bid_qty)));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim 
        = (vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__proj_pos 
           > (IData)(vlSelfRef.cfg_max_pos));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_collar 
        = ((vlSelfRef.ask_price < vlSelfRef.cfg_min_price) 
           | (vlSelfRef.ask_price > vlSelfRef.cfg_max_price));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty 
        = (0U == (IData)(vlSelfRef.ask_qty));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__proj_pos 
        = (0x1ffffU & ((IData)(vlSelfRef.ask_cur_pos) 
                       + (IData)(vlSelfRef.ask_qty)));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim 
        = (vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__proj_pos 
           > (IData)(vlSelfRef.cfg_max_pos));
    if (vlSelfRef.kill_switch) {
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code = 4U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code = 4U;
    } else {
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code 
            = ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty)
                ? 3U : ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_collar)
                         ? 1U : ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim)
                                  ? 2U : 0U)));
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code 
            = ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty)
                ? 3U : ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_collar)
                         ? 1U : ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim)
                                  ? 2U : 0U)));
    }
    vlSelfRef.bid_s_ready = (1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall)));
    vlSelfRef.ask_s_ready = (1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall)));
}

void Vorder_gate_top___024root___eval_triggers__ico(Vorder_gate_top___024root* vlSelf);

bool Vorder_gate_top___024root___eval_phase__ico(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_phase__ico\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    CData/*0:0*/ __VicoExecute;
    // Body
    Vorder_gate_top___024root___eval_triggers__ico(vlSelf);
    __VicoExecute = vlSelfRef.__VicoTriggered.any();
    if (__VicoExecute) {
        Vorder_gate_top___024root___eval_ico(vlSelf);
    }
    return (__VicoExecute);
}

void Vorder_gate_top___024root___eval_act(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_act\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
}

void Vorder_gate_top___024root___nba_sequent__TOP__0(Vorder_gate_top___024root* vlSelf);

void Vorder_gate_top___024root___eval_nba(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_nba\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if ((3ULL & vlSelfRef.__VnbaTriggered.word(0U))) {
        Vorder_gate_top___024root___nba_sequent__TOP__0(vlSelf);
        vlSelfRef.__Vm_traceActivity[2U] = 1U;
    }
}

VL_INLINE_OPT void Vorder_gate_top___024root___nba_sequent__TOP__0(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___nba_sequent__TOP__0\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if (vlSelfRef.rst_n) {
        vlSelfRef.order_gate_top__DOT__tick_seq = ((IData)(1U) 
                                                   + vlSelfRef.order_gate_top__DOT__tick_seq);
        if (vlSelfRef.kill_switch) {
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__lane_state = 3U;
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__lane_state = 3U;
        } else {
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__lane_state 
                = ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall)
                    ? 2U : ((((IData)(vlSelfRef.bid_s_valid) 
                              | (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid)) 
                             | (IData)(vlSelfRef.bid_m_valid))
                             ? 1U : 0U));
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__lane_state 
                = ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall)
                    ? 2U : ((((IData)(vlSelfRef.ask_s_valid) 
                              | (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid)) 
                             | (IData)(vlSelfRef.ask_m_valid))
                             ? 1U : 0U));
        }
        if ((1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall)))) {
            vlSelfRef.order_gate_top__DOT__ask_m_order_id_unused 
                = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_order_id;
            vlSelfRef.order_gate_top__DOT__ask_m_price_unused 
                = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_price;
            if ((((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid) 
                  & (0U == (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code))) 
                 & (~ (IData)(vlSelfRef.kill_switch)))) {
                vlSelfRef.ask_cur_pos = (0xffffU & 
                                         ((IData)(vlSelfRef.ask_cur_pos) 
                                          + (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty)));
                vlSelfRef.ask_m_valid = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid;
                vlSelfRef.order_gate_top__DOT__ask_m_qty_unused 
                    = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty;
                vlSelfRef.ask_m_reject_code = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code;
                vlSelfRef.ask_m_accept = 1U;
            } else {
                vlSelfRef.ask_m_valid = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid;
                vlSelfRef.order_gate_top__DOT__ask_m_qty_unused 
                    = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty;
                vlSelfRef.ask_m_reject_code = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code;
                vlSelfRef.ask_m_accept = 0U;
            }
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_order_id 
                = vlSelfRef.ask_order_id;
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_price 
                = vlSelfRef.ask_price;
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty 
                = vlSelfRef.ask_qty;
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid 
                = vlSelfRef.ask_s_valid;
            vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code 
                = vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code;
        }
        if ((1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall)))) {
            vlSelfRef.order_gate_top__DOT__bid_m_order_id_unused 
                = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_order_id;
            vlSelfRef.order_gate_top__DOT__bid_m_price_unused 
                = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_price;
            if ((((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid) 
                  & (0U == (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code))) 
                 & (~ (IData)(vlSelfRef.kill_switch)))) {
                vlSelfRef.bid_cur_pos = (0xffffU & 
                                         ((IData)(vlSelfRef.bid_cur_pos) 
                                          + (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty)));
                vlSelfRef.bid_m_valid = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid;
                vlSelfRef.order_gate_top__DOT__bid_m_qty_unused 
                    = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty;
                vlSelfRef.bid_m_reject_code = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code;
                vlSelfRef.bid_m_accept = 1U;
            } else {
                vlSelfRef.bid_m_valid = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid;
                vlSelfRef.order_gate_top__DOT__bid_m_qty_unused 
                    = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty;
                vlSelfRef.bid_m_reject_code = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code;
                vlSelfRef.bid_m_accept = 0U;
            }
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_order_id 
                = vlSelfRef.bid_order_id;
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_price 
                = vlSelfRef.bid_price;
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty 
                = vlSelfRef.bid_qty;
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid 
                = vlSelfRef.bid_s_valid;
            vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code 
                = vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code;
        }
    } else {
        vlSelfRef.order_gate_top__DOT__tick_seq = 0U;
        vlSelfRef.order_gate_top__DOT__bid_m_order_id_unused = 0U;
        vlSelfRef.order_gate_top__DOT__bid_m_price_unused = 0U;
        vlSelfRef.order_gate_top__DOT__ask_m_order_id_unused = 0U;
        vlSelfRef.order_gate_top__DOT__ask_m_price_unused = 0U;
        vlSelfRef.bid_cur_pos = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__lane_state = 0U;
        vlSelfRef.bid_m_valid = 0U;
        vlSelfRef.bid_m_accept = 0U;
        vlSelfRef.bid_m_reject_code = 0U;
        vlSelfRef.order_gate_top__DOT__bid_m_qty_unused = 0U;
        vlSelfRef.ask_cur_pos = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__lane_state = 0U;
        vlSelfRef.ask_m_valid = 0U;
        vlSelfRef.ask_m_accept = 0U;
        vlSelfRef.ask_m_reject_code = 0U;
        vlSelfRef.order_gate_top__DOT__ask_m_qty_unused = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_order_id = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_price = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_order_id = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_price = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid = 0U;
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid = 0U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code = 0U;
    }
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall 
        = ((~ (IData)(vlSelfRef.bid_m_ready)) & (IData)(vlSelfRef.bid_m_valid));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_collar 
        = ((vlSelfRef.bid_price < vlSelfRef.cfg_min_price) 
           | (vlSelfRef.bid_price > vlSelfRef.cfg_max_price));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty 
        = (0U == (IData)(vlSelfRef.bid_qty));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__proj_pos 
        = (0x1ffffU & ((IData)(vlSelfRef.bid_cur_pos) 
                       + (IData)(vlSelfRef.bid_qty)));
    vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim 
        = (vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__proj_pos 
           > (IData)(vlSelfRef.cfg_max_pos));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall 
        = ((~ (IData)(vlSelfRef.ask_m_ready)) & (IData)(vlSelfRef.ask_m_valid));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_collar 
        = ((vlSelfRef.ask_price < vlSelfRef.cfg_min_price) 
           | (vlSelfRef.ask_price > vlSelfRef.cfg_max_price));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty 
        = (0U == (IData)(vlSelfRef.ask_qty));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__proj_pos 
        = (0x1ffffU & ((IData)(vlSelfRef.ask_cur_pos) 
                       + (IData)(vlSelfRef.ask_qty)));
    vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim 
        = (vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__proj_pos 
           > (IData)(vlSelfRef.cfg_max_pos));
    if (vlSelfRef.kill_switch) {
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code = 4U;
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code = 4U;
    } else {
        vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code 
            = ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty)
                ? 3U : ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_collar)
                         ? 1U : ((IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim)
                                  ? 2U : 0U)));
        vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code 
            = ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty)
                ? 3U : ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_collar)
                         ? 1U : ((IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim)
                                  ? 2U : 0U)));
    }
    vlSelfRef.bid_s_ready = (1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall)));
    vlSelfRef.ask_s_ready = (1U & (~ (IData)(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall)));
}

void Vorder_gate_top___024root___eval_triggers__act(Vorder_gate_top___024root* vlSelf);

bool Vorder_gate_top___024root___eval_phase__act(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_phase__act\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    VlTriggerVec<2> __VpreTriggered;
    CData/*0:0*/ __VactExecute;
    // Body
    Vorder_gate_top___024root___eval_triggers__act(vlSelf);
    __VactExecute = vlSelfRef.__VactTriggered.any();
    if (__VactExecute) {
        __VpreTriggered.andNot(vlSelfRef.__VactTriggered, vlSelfRef.__VnbaTriggered);
        vlSelfRef.__VnbaTriggered.thisOr(vlSelfRef.__VactTriggered);
        Vorder_gate_top___024root___eval_act(vlSelf);
    }
    return (__VactExecute);
}

bool Vorder_gate_top___024root___eval_phase__nba(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_phase__nba\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    CData/*0:0*/ __VnbaExecute;
    // Body
    __VnbaExecute = vlSelfRef.__VnbaTriggered.any();
    if (__VnbaExecute) {
        Vorder_gate_top___024root___eval_nba(vlSelf);
        vlSelfRef.__VnbaTriggered.clear();
    }
    return (__VnbaExecute);
}

#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__ico(Vorder_gate_top___024root* vlSelf);
#endif  // VL_DEBUG
#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__nba(Vorder_gate_top___024root* vlSelf);
#endif  // VL_DEBUG
#ifdef VL_DEBUG
VL_ATTR_COLD void Vorder_gate_top___024root___dump_triggers__act(Vorder_gate_top___024root* vlSelf);
#endif  // VL_DEBUG

void Vorder_gate_top___024root___eval(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    IData/*31:0*/ __VicoIterCount;
    CData/*0:0*/ __VicoContinue;
    IData/*31:0*/ __VnbaIterCount;
    CData/*0:0*/ __VnbaContinue;
    // Body
    __VicoIterCount = 0U;
    vlSelfRef.__VicoFirstIteration = 1U;
    __VicoContinue = 1U;
    while (__VicoContinue) {
        if (VL_UNLIKELY((0x64U < __VicoIterCount))) {
#ifdef VL_DEBUG
            Vorder_gate_top___024root___dump_triggers__ico(vlSelf);
#endif
            VL_FATAL_MT("order_gate_top.sv", 6, "", "Input combinational region did not converge.");
        }
        __VicoIterCount = ((IData)(1U) + __VicoIterCount);
        __VicoContinue = 0U;
        if (Vorder_gate_top___024root___eval_phase__ico(vlSelf)) {
            __VicoContinue = 1U;
        }
        vlSelfRef.__VicoFirstIteration = 0U;
    }
    __VnbaIterCount = 0U;
    __VnbaContinue = 1U;
    while (__VnbaContinue) {
        if (VL_UNLIKELY((0x64U < __VnbaIterCount))) {
#ifdef VL_DEBUG
            Vorder_gate_top___024root___dump_triggers__nba(vlSelf);
#endif
            VL_FATAL_MT("order_gate_top.sv", 6, "", "NBA region did not converge.");
        }
        __VnbaIterCount = ((IData)(1U) + __VnbaIterCount);
        __VnbaContinue = 0U;
        vlSelfRef.__VactIterCount = 0U;
        vlSelfRef.__VactContinue = 1U;
        while (vlSelfRef.__VactContinue) {
            if (VL_UNLIKELY((0x64U < vlSelfRef.__VactIterCount))) {
#ifdef VL_DEBUG
                Vorder_gate_top___024root___dump_triggers__act(vlSelf);
#endif
                VL_FATAL_MT("order_gate_top.sv", 6, "", "Active region did not converge.");
            }
            vlSelfRef.__VactIterCount = ((IData)(1U) 
                                         + vlSelfRef.__VactIterCount);
            vlSelfRef.__VactContinue = 0U;
            if (Vorder_gate_top___024root___eval_phase__act(vlSelf)) {
                vlSelfRef.__VactContinue = 1U;
            }
        }
        if (Vorder_gate_top___024root___eval_phase__nba(vlSelf)) {
            __VnbaContinue = 1U;
        }
    }
}

#ifdef VL_DEBUG
void Vorder_gate_top___024root___eval_debug_assertions(Vorder_gate_top___024root* vlSelf) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root___eval_debug_assertions\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Body
    if (VL_UNLIKELY((vlSelfRef.clk & 0xfeU))) {
        Verilated::overWidthError("clk");}
    if (VL_UNLIKELY((vlSelfRef.rst_n & 0xfeU))) {
        Verilated::overWidthError("rst_n");}
    if (VL_UNLIKELY((vlSelfRef.kill_switch & 0xfeU))) {
        Verilated::overWidthError("kill_switch");}
    if (VL_UNLIKELY((vlSelfRef.bid_s_valid & 0xfeU))) {
        Verilated::overWidthError("bid_s_valid");}
    if (VL_UNLIKELY((vlSelfRef.bid_m_ready & 0xfeU))) {
        Verilated::overWidthError("bid_m_ready");}
    if (VL_UNLIKELY((vlSelfRef.ask_s_valid & 0xfeU))) {
        Verilated::overWidthError("ask_s_valid");}
    if (VL_UNLIKELY((vlSelfRef.ask_m_ready & 0xfeU))) {
        Verilated::overWidthError("ask_m_ready");}
}
#endif  // VL_DEBUG

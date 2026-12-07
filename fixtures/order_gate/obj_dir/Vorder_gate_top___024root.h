// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Design internal header
// See Vorder_gate_top.h for the primary calling header

#ifndef VERILATED_VORDER_GATE_TOP___024ROOT_H_
#define VERILATED_VORDER_GATE_TOP___024ROOT_H_  // guard

#include "verilated.h"


class Vorder_gate_top__Syms;

class alignas(VL_CACHE_LINE_BYTES) Vorder_gate_top___024root final : public VerilatedModule {
  public:

    // DESIGN SPECIFIC STATE
    VL_IN8(clk,0,0);
    VL_IN8(rst_n,0,0);
    VL_IN8(kill_switch,0,0);
    VL_IN8(bid_s_valid,0,0);
    VL_OUT8(bid_s_ready,0,0);
    VL_OUT8(bid_m_valid,0,0);
    VL_IN8(bid_m_ready,0,0);
    VL_OUT8(bid_m_accept,0,0);
    VL_OUT8(bid_m_reject_code,2,0);
    VL_IN8(ask_s_valid,0,0);
    VL_OUT8(ask_s_ready,0,0);
    VL_OUT8(ask_m_valid,0,0);
    VL_IN8(ask_m_ready,0,0);
    VL_OUT8(ask_m_accept,0,0);
    VL_OUT8(ask_m_reject_code,2,0);
    CData/*1:0*/ order_gate_top__DOT__u_bid_lane__DOT__lane_state;
    CData/*0:0*/ order_gate_top__DOT__u_bid_lane__DOT__s1_valid;
    CData/*2:0*/ order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code;
    CData/*0:0*/ order_gate_top__DOT__u_bid_lane__DOT__pipe_stall;
    CData/*0:0*/ order_gate_top__DOT__u_bid_lane__DOT__bad_collar;
    CData/*0:0*/ order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty;
    CData/*0:0*/ order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim;
    CData/*2:0*/ order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code;
    CData/*1:0*/ order_gate_top__DOT__u_ask_lane__DOT__lane_state;
    CData/*0:0*/ order_gate_top__DOT__u_ask_lane__DOT__s1_valid;
    CData/*2:0*/ order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code;
    CData/*0:0*/ order_gate_top__DOT__u_ask_lane__DOT__pipe_stall;
    CData/*0:0*/ order_gate_top__DOT__u_ask_lane__DOT__bad_collar;
    CData/*0:0*/ order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty;
    CData/*0:0*/ order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim;
    CData/*2:0*/ order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code;
    CData/*0:0*/ __VstlFirstIteration;
    CData/*0:0*/ __VicoFirstIteration;
    CData/*0:0*/ __Vtrigprevexpr___TOP__clk__0;
    CData/*0:0*/ __Vtrigprevexpr___TOP__rst_n__0;
    CData/*0:0*/ __VactContinue;
    VL_IN16(cfg_max_pos,15,0);
    VL_IN16(bid_order_id,15,0);
    VL_IN16(bid_qty,15,0);
    VL_OUT16(bid_cur_pos,15,0);
    VL_IN16(ask_order_id,15,0);
    VL_IN16(ask_qty,15,0);
    VL_OUT16(ask_cur_pos,15,0);
    SData/*15:0*/ order_gate_top__DOT__bid_m_order_id_unused;
    SData/*15:0*/ order_gate_top__DOT__bid_m_qty_unused;
    SData/*15:0*/ order_gate_top__DOT__ask_m_order_id_unused;
    SData/*15:0*/ order_gate_top__DOT__ask_m_qty_unused;
    SData/*15:0*/ order_gate_top__DOT__u_bid_lane__DOT__s1_order_id;
    SData/*15:0*/ order_gate_top__DOT__u_bid_lane__DOT__s1_qty;
    SData/*15:0*/ order_gate_top__DOT__u_ask_lane__DOT__s1_order_id;
    SData/*15:0*/ order_gate_top__DOT__u_ask_lane__DOT__s1_qty;
    VL_IN(cfg_min_price,31,0);
    VL_IN(cfg_max_price,31,0);
    VL_IN(bid_price,31,0);
    VL_IN(ask_price,31,0);
    IData/*31:0*/ order_gate_top__DOT__tick_seq;
    IData/*31:0*/ order_gate_top__DOT__bid_m_price_unused;
    IData/*31:0*/ order_gate_top__DOT__ask_m_price_unused;
    IData/*31:0*/ order_gate_top__DOT__u_bid_lane__DOT__s1_price;
    IData/*16:0*/ order_gate_top__DOT__u_bid_lane__DOT__proj_pos;
    IData/*31:0*/ order_gate_top__DOT__u_ask_lane__DOT__s1_price;
    IData/*16:0*/ order_gate_top__DOT__u_ask_lane__DOT__proj_pos;
    IData/*31:0*/ __VactIterCount;
    VlUnpacked<CData/*0:0*/, 3> __Vm_traceActivity;
    VlTriggerVec<1> __VstlTriggered;
    VlTriggerVec<1> __VicoTriggered;
    VlTriggerVec<2> __VactTriggered;
    VlTriggerVec<2> __VnbaTriggered;

    // INTERNAL VARIABLES
    Vorder_gate_top__Syms* const vlSymsp;

    // CONSTRUCTORS
    Vorder_gate_top___024root(Vorder_gate_top__Syms* symsp, const char* v__name);
    ~Vorder_gate_top___024root();
    VL_UNCOPYABLE(Vorder_gate_top___024root);

    // INTERNAL METHODS
    void __Vconfigure(bool first);
};


#endif  // guard

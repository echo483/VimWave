// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Tracing implementation internals
#include "verilated_fst_c.h"
#include "Vorder_gate_top__Syms.h"


void Vorder_gate_top___024root__trace_chg_0_sub_0(Vorder_gate_top___024root* vlSelf, VerilatedFst::Buffer* bufp);

void Vorder_gate_top___024root__trace_chg_0(void* voidSelf, VerilatedFst::Buffer* bufp) {
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root__trace_chg_0\n"); );
    // Init
    Vorder_gate_top___024root* const __restrict vlSelf VL_ATTR_UNUSED = static_cast<Vorder_gate_top___024root*>(voidSelf);
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    if (VL_UNLIKELY(!vlSymsp->__Vm_activity)) return;
    // Body
    Vorder_gate_top___024root__trace_chg_0_sub_0((&vlSymsp->TOP), bufp);
}

void Vorder_gate_top___024root__trace_chg_0_sub_0(Vorder_gate_top___024root* vlSelf, VerilatedFst::Buffer* bufp) {
    (void)vlSelf;  // Prevent unused variable warning
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root__trace_chg_0_sub_0\n"); );
    auto& vlSelfRef = std::ref(*vlSelf).get();
    // Init
    uint32_t* const oldp VL_ATTR_UNUSED = bufp->oldp(vlSymsp->__Vm_baseCode + 1);
    // Body
    if (VL_UNLIKELY((vlSelfRef.__Vm_traceActivity[1U] 
                     | vlSelfRef.__Vm_traceActivity
                     [2U]))) {
        bufp->chgBit(oldp+0,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__pipe_stall));
        bufp->chgBit(oldp+1,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_collar));
        bufp->chgBit(oldp+2,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_zero_qty));
        bufp->chgBit(oldp+3,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__bad_pos_lim));
        bufp->chgCData(oldp+4,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__eval_reject_code),3);
        bufp->chgIData(oldp+5,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__proj_pos),17);
        bufp->chgBit(oldp+6,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__pipe_stall));
        bufp->chgBit(oldp+7,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_collar));
        bufp->chgBit(oldp+8,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_zero_qty));
        bufp->chgBit(oldp+9,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__bad_pos_lim));
        bufp->chgCData(oldp+10,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__eval_reject_code),3);
        bufp->chgIData(oldp+11,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__proj_pos),17);
    }
    if (VL_UNLIKELY(vlSelfRef.__Vm_traceActivity[2U])) {
        bufp->chgIData(oldp+12,(vlSelfRef.order_gate_top__DOT__tick_seq),32);
        bufp->chgSData(oldp+13,(vlSelfRef.order_gate_top__DOT__bid_m_order_id_unused),16);
        bufp->chgIData(oldp+14,(vlSelfRef.order_gate_top__DOT__bid_m_price_unused),32);
        bufp->chgSData(oldp+15,(vlSelfRef.order_gate_top__DOT__bid_m_qty_unused),16);
        bufp->chgSData(oldp+16,(vlSelfRef.order_gate_top__DOT__ask_m_order_id_unused),16);
        bufp->chgIData(oldp+17,(vlSelfRef.order_gate_top__DOT__ask_m_price_unused),32);
        bufp->chgSData(oldp+18,(vlSelfRef.order_gate_top__DOT__ask_m_qty_unused),16);
        bufp->chgCData(oldp+19,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__lane_state),2);
        bufp->chgBit(oldp+20,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_valid));
        bufp->chgSData(oldp+21,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_order_id),16);
        bufp->chgIData(oldp+22,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_price),32);
        bufp->chgSData(oldp+23,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_qty),16);
        bufp->chgCData(oldp+24,(vlSelfRef.order_gate_top__DOT__u_ask_lane__DOT__s1_reject_code),3);
        bufp->chgCData(oldp+25,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__lane_state),2);
        bufp->chgBit(oldp+26,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_valid));
        bufp->chgSData(oldp+27,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_order_id),16);
        bufp->chgIData(oldp+28,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_price),32);
        bufp->chgSData(oldp+29,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_qty),16);
        bufp->chgCData(oldp+30,(vlSelfRef.order_gate_top__DOT__u_bid_lane__DOT__s1_reject_code),3);
    }
    bufp->chgBit(oldp+31,(vlSelfRef.clk));
    bufp->chgBit(oldp+32,(vlSelfRef.rst_n));
    bufp->chgBit(oldp+33,(vlSelfRef.kill_switch));
    bufp->chgIData(oldp+34,(vlSelfRef.cfg_min_price),32);
    bufp->chgIData(oldp+35,(vlSelfRef.cfg_max_price),32);
    bufp->chgSData(oldp+36,(vlSelfRef.cfg_max_pos),16);
    bufp->chgBit(oldp+37,(vlSelfRef.bid_s_valid));
    bufp->chgBit(oldp+38,(vlSelfRef.bid_s_ready));
    bufp->chgSData(oldp+39,(vlSelfRef.bid_order_id),16);
    bufp->chgIData(oldp+40,(vlSelfRef.bid_price),32);
    bufp->chgSData(oldp+41,(vlSelfRef.bid_qty),16);
    bufp->chgBit(oldp+42,(vlSelfRef.bid_m_valid));
    bufp->chgBit(oldp+43,(vlSelfRef.bid_m_ready));
    bufp->chgBit(oldp+44,(vlSelfRef.bid_m_accept));
    bufp->chgCData(oldp+45,(vlSelfRef.bid_m_reject_code),3);
    bufp->chgSData(oldp+46,(vlSelfRef.bid_cur_pos),16);
    bufp->chgBit(oldp+47,(vlSelfRef.ask_s_valid));
    bufp->chgBit(oldp+48,(vlSelfRef.ask_s_ready));
    bufp->chgSData(oldp+49,(vlSelfRef.ask_order_id),16);
    bufp->chgIData(oldp+50,(vlSelfRef.ask_price),32);
    bufp->chgSData(oldp+51,(vlSelfRef.ask_qty),16);
    bufp->chgBit(oldp+52,(vlSelfRef.ask_m_valid));
    bufp->chgBit(oldp+53,(vlSelfRef.ask_m_ready));
    bufp->chgBit(oldp+54,(vlSelfRef.ask_m_accept));
    bufp->chgCData(oldp+55,(vlSelfRef.ask_m_reject_code),3);
    bufp->chgSData(oldp+56,(vlSelfRef.ask_cur_pos),16);
}

void Vorder_gate_top___024root__trace_cleanup(void* voidSelf, VerilatedFst* /*unused*/) {
    VL_DEBUG_IF(VL_DBG_MSGF("+    Vorder_gate_top___024root__trace_cleanup\n"); );
    // Init
    Vorder_gate_top___024root* const __restrict vlSelf VL_ATTR_UNUSED = static_cast<Vorder_gate_top___024root*>(voidSelf);
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    // Body
    vlSymsp->__Vm_activity = false;
    vlSymsp->TOP.__Vm_traceActivity[0U] = 0U;
    vlSymsp->TOP.__Vm_traceActivity[1U] = 0U;
    vlSymsp->TOP.__Vm_traceActivity[2U] = 0U;
}

// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Model implementation (design independent parts)

#include "Vorder_gate_top__pch.h"
#include "verilated_fst_c.h"

//============================================================
// Constructors

Vorder_gate_top::Vorder_gate_top(VerilatedContext* _vcontextp__, const char* _vcname__)
    : VerilatedModel{*_vcontextp__}
    , vlSymsp{new Vorder_gate_top__Syms(contextp(), _vcname__, this)}
    , clk{vlSymsp->TOP.clk}
    , rst_n{vlSymsp->TOP.rst_n}
    , kill_switch{vlSymsp->TOP.kill_switch}
    , bid_s_valid{vlSymsp->TOP.bid_s_valid}
    , bid_s_ready{vlSymsp->TOP.bid_s_ready}
    , bid_m_valid{vlSymsp->TOP.bid_m_valid}
    , bid_m_ready{vlSymsp->TOP.bid_m_ready}
    , bid_m_accept{vlSymsp->TOP.bid_m_accept}
    , bid_m_reject_code{vlSymsp->TOP.bid_m_reject_code}
    , ask_s_valid{vlSymsp->TOP.ask_s_valid}
    , ask_s_ready{vlSymsp->TOP.ask_s_ready}
    , ask_m_valid{vlSymsp->TOP.ask_m_valid}
    , ask_m_ready{vlSymsp->TOP.ask_m_ready}
    , ask_m_accept{vlSymsp->TOP.ask_m_accept}
    , ask_m_reject_code{vlSymsp->TOP.ask_m_reject_code}
    , cfg_max_pos{vlSymsp->TOP.cfg_max_pos}
    , bid_order_id{vlSymsp->TOP.bid_order_id}
    , bid_qty{vlSymsp->TOP.bid_qty}
    , bid_cur_pos{vlSymsp->TOP.bid_cur_pos}
    , ask_order_id{vlSymsp->TOP.ask_order_id}
    , ask_qty{vlSymsp->TOP.ask_qty}
    , ask_cur_pos{vlSymsp->TOP.ask_cur_pos}
    , cfg_min_price{vlSymsp->TOP.cfg_min_price}
    , cfg_max_price{vlSymsp->TOP.cfg_max_price}
    , bid_price{vlSymsp->TOP.bid_price}
    , ask_price{vlSymsp->TOP.ask_price}
    , rootp{&(vlSymsp->TOP)}
{
    // Register model with the context
    contextp()->addModel(this);
    contextp()->traceBaseModelCbAdd(
        [this](VerilatedTraceBaseC* tfp, int levels, int options) { traceBaseModel(tfp, levels, options); });
}

Vorder_gate_top::Vorder_gate_top(const char* _vcname__)
    : Vorder_gate_top(Verilated::threadContextp(), _vcname__)
{
}

//============================================================
// Destructor

Vorder_gate_top::~Vorder_gate_top() {
    delete vlSymsp;
}

//============================================================
// Evaluation function

#ifdef VL_DEBUG
void Vorder_gate_top___024root___eval_debug_assertions(Vorder_gate_top___024root* vlSelf);
#endif  // VL_DEBUG
void Vorder_gate_top___024root___eval_static(Vorder_gate_top___024root* vlSelf);
void Vorder_gate_top___024root___eval_initial(Vorder_gate_top___024root* vlSelf);
void Vorder_gate_top___024root___eval_settle(Vorder_gate_top___024root* vlSelf);
void Vorder_gate_top___024root___eval(Vorder_gate_top___024root* vlSelf);

void Vorder_gate_top::eval_step() {
    VL_DEBUG_IF(VL_DBG_MSGF("+++++TOP Evaluate Vorder_gate_top::eval_step\n"); );
#ifdef VL_DEBUG
    // Debug assertions
    Vorder_gate_top___024root___eval_debug_assertions(&(vlSymsp->TOP));
#endif  // VL_DEBUG
    vlSymsp->__Vm_activity = true;
    vlSymsp->__Vm_deleter.deleteAll();
    if (VL_UNLIKELY(!vlSymsp->__Vm_didInit)) {
        vlSymsp->__Vm_didInit = true;
        VL_DEBUG_IF(VL_DBG_MSGF("+ Initial\n"););
        Vorder_gate_top___024root___eval_static(&(vlSymsp->TOP));
        Vorder_gate_top___024root___eval_initial(&(vlSymsp->TOP));
        Vorder_gate_top___024root___eval_settle(&(vlSymsp->TOP));
    }
    VL_DEBUG_IF(VL_DBG_MSGF("+ Eval\n"););
    Vorder_gate_top___024root___eval(&(vlSymsp->TOP));
    // Evaluate cleanup
    Verilated::endOfEval(vlSymsp->__Vm_evalMsgQp);
}

//============================================================
// Events and timing
bool Vorder_gate_top::eventsPending() { return false; }

uint64_t Vorder_gate_top::nextTimeSlot() {
    VL_FATAL_MT(__FILE__, __LINE__, "", "No delays in the design");
    return 0;
}

//============================================================
// Utilities

const char* Vorder_gate_top::name() const {
    return vlSymsp->name();
}

//============================================================
// Invoke final blocks

void Vorder_gate_top___024root___eval_final(Vorder_gate_top___024root* vlSelf);

VL_ATTR_COLD void Vorder_gate_top::final() {
    Vorder_gate_top___024root___eval_final(&(vlSymsp->TOP));
}

//============================================================
// Implementations of abstract methods from VerilatedModel

const char* Vorder_gate_top::hierName() const { return vlSymsp->name(); }
const char* Vorder_gate_top::modelName() const { return "Vorder_gate_top"; }
unsigned Vorder_gate_top::threads() const { return 1; }
void Vorder_gate_top::prepareClone() const { contextp()->prepareClone(); }
void Vorder_gate_top::atClone() const {
    contextp()->threadPoolpOnClone();
}
std::unique_ptr<VerilatedTraceConfig> Vorder_gate_top::traceConfig() const {
    return std::unique_ptr<VerilatedTraceConfig>{new VerilatedTraceConfig{false, false, false}};
};

//============================================================
// Trace configuration

void Vorder_gate_top___024root__trace_decl_types(VerilatedFst* tracep);

void Vorder_gate_top___024root__trace_init_top(Vorder_gate_top___024root* vlSelf, VerilatedFst* tracep);

VL_ATTR_COLD static void trace_init(void* voidSelf, VerilatedFst* tracep, uint32_t code) {
    // Callback from tracep->open()
    Vorder_gate_top___024root* const __restrict vlSelf VL_ATTR_UNUSED = static_cast<Vorder_gate_top___024root*>(voidSelf);
    Vorder_gate_top__Syms* const __restrict vlSymsp VL_ATTR_UNUSED = vlSelf->vlSymsp;
    if (!vlSymsp->_vm_contextp__->calcUnusedSigs()) {
        VL_FATAL_MT(__FILE__, __LINE__, __FILE__,
            "Turning on wave traces requires Verilated::traceEverOn(true) call before time 0.");
    }
    vlSymsp->__Vm_baseCode = code;
    tracep->pushPrefix(std::string{vlSymsp->name()}, VerilatedTracePrefixType::SCOPE_MODULE);
    Vorder_gate_top___024root__trace_decl_types(tracep);
    Vorder_gate_top___024root__trace_init_top(vlSelf, tracep);
    tracep->popPrefix();
}

VL_ATTR_COLD void Vorder_gate_top___024root__trace_register(Vorder_gate_top___024root* vlSelf, VerilatedFst* tracep);

VL_ATTR_COLD void Vorder_gate_top::traceBaseModel(VerilatedTraceBaseC* tfp, int levels, int options) {
    (void)levels; (void)options;
    VerilatedFstC* const stfp = dynamic_cast<VerilatedFstC*>(tfp);
    if (VL_UNLIKELY(!stfp)) {
        vl_fatal(__FILE__, __LINE__, __FILE__,"'Vorder_gate_top::trace()' called on non-VerilatedFstC object;"
            " use --trace-fst with VerilatedFst object, and --trace with VerilatedVcd object");
    }
    stfp->spTrace()->addModel(this);
    stfp->spTrace()->addInitCb(&trace_init, &(vlSymsp->TOP));
    Vorder_gate_top___024root__trace_register(&(vlSymsp->TOP), stfp->spTrace());
}

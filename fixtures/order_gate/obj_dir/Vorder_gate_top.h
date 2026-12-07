// Verilated -*- C++ -*-
// DESCRIPTION: Verilator output: Primary model header
//
// This header should be included by all source files instantiating the design.
// The class here is then constructed to instantiate the design.
// See the Verilator manual for examples.

#ifndef VERILATED_VORDER_GATE_TOP_H_
#define VERILATED_VORDER_GATE_TOP_H_  // guard

#include "verilated.h"

class Vorder_gate_top__Syms;
class Vorder_gate_top___024root;
class VerilatedFstC;

// This class is the main interface to the Verilated model
class alignas(VL_CACHE_LINE_BYTES) Vorder_gate_top VL_NOT_FINAL : public VerilatedModel {
  private:
    // Symbol table holding complete model state (owned by this class)
    Vorder_gate_top__Syms* const vlSymsp;

  public:

    // CONSTEXPR CAPABILITIES
    // Verilated with --trace?
    static constexpr bool traceCapable = true;

    // PORTS
    // The application code writes and reads these signals to
    // propagate new values into/out from the Verilated model.
    VL_IN8(&clk,0,0);
    VL_IN8(&rst_n,0,0);
    VL_IN8(&kill_switch,0,0);
    VL_IN8(&bid_s_valid,0,0);
    VL_OUT8(&bid_s_ready,0,0);
    VL_OUT8(&bid_m_valid,0,0);
    VL_IN8(&bid_m_ready,0,0);
    VL_OUT8(&bid_m_accept,0,0);
    VL_OUT8(&bid_m_reject_code,2,0);
    VL_IN8(&ask_s_valid,0,0);
    VL_OUT8(&ask_s_ready,0,0);
    VL_OUT8(&ask_m_valid,0,0);
    VL_IN8(&ask_m_ready,0,0);
    VL_OUT8(&ask_m_accept,0,0);
    VL_OUT8(&ask_m_reject_code,2,0);
    VL_IN16(&cfg_max_pos,15,0);
    VL_IN16(&bid_order_id,15,0);
    VL_IN16(&bid_qty,15,0);
    VL_OUT16(&bid_cur_pos,15,0);
    VL_IN16(&ask_order_id,15,0);
    VL_IN16(&ask_qty,15,0);
    VL_OUT16(&ask_cur_pos,15,0);
    VL_IN(&cfg_min_price,31,0);
    VL_IN(&cfg_max_price,31,0);
    VL_IN(&bid_price,31,0);
    VL_IN(&ask_price,31,0);

    // CELLS
    // Public to allow access to /* verilator public */ items.
    // Otherwise the application code can consider these internals.

    // Root instance pointer to allow access to model internals,
    // including inlined /* verilator public_flat_* */ items.
    Vorder_gate_top___024root* const rootp;

    // CONSTRUCTORS
    /// Construct the model; called by application code
    /// If contextp is null, then the model will use the default global context
    /// If name is "", then makes a wrapper with a
    /// single model invisible with respect to DPI scope names.
    explicit Vorder_gate_top(VerilatedContext* contextp, const char* name = "TOP");
    explicit Vorder_gate_top(const char* name = "TOP");
    /// Destroy the model; called (often implicitly) by application code
    virtual ~Vorder_gate_top();
  private:
    VL_UNCOPYABLE(Vorder_gate_top);  ///< Copying not allowed

  public:
    // API METHODS
    /// Evaluate the model.  Application must call when inputs change.
    void eval() { eval_step(); }
    /// Evaluate when calling multiple units/models per time step.
    void eval_step();
    /// Evaluate at end of a timestep for tracing, when using eval_step().
    /// Application must call after all eval() and before time changes.
    void eval_end_step() {}
    /// Simulation complete, run final blocks.  Application must call on completion.
    void final();
    /// Are there scheduled events to handle?
    bool eventsPending();
    /// Returns time at next time slot. Aborts if !eventsPending()
    uint64_t nextTimeSlot();
    /// Trace signals in the model; called by application code
    void trace(VerilatedTraceBaseC* tfp, int levels, int options = 0) { contextp()->trace(tfp, levels, options); }
    /// Retrieve name of this model instance (as passed to constructor).
    const char* name() const;

    // Abstract methods from VerilatedModel
    const char* hierName() const override final;
    const char* modelName() const override final;
    unsigned threads() const override final;
    /// Prepare for cloning the model at the process level (e.g. fork in Linux)
    /// Release necessary resources. Called before cloning.
    void prepareClone() const;
    /// Re-init after cloning the model at the process level (e.g. fork in Linux)
    /// Re-allocate necessary resources. Called after cloning.
    void atClone() const;
    std::unique_ptr<VerilatedTraceConfig> traceConfig() const override final;
  private:
    // Internal functions - trace registration
    void traceBaseModel(VerilatedTraceBaseC* tfp, int levels, int options);
};

#endif  // guard

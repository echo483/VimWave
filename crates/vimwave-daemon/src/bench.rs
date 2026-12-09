use std::collections::HashMap;
use std::io::{BufWriter, Write};
use std::time::Instant;

use crate::engine::WaveformEngine;
use crate::protocol::{
    EdgeParams, FindParams, MeasureParams, QueryWindowParams, ScopesParams, SearchSignalsParams,
};

fn median_ms(mut samples: Vec<f64>) -> f64 {
    samples.sort_by(|a, b| a.total_cmp(b));
    samples[samples.len() / 2]
}

fn fmt_ms(ms: f64) -> String {
    if ms < 0.01 {
        format!("{:.1} µs", ms * 1000.0)
    } else if ms < 1.0 {
        format!("{:.3} ms", ms)
    } else {
        format!("{:.2} ms", ms)
    }
}

pub fn run() {
    let tmp = std::env::temp_dir();

    // 1. 100k-cycle / 200k-step pipeline VCD
    let vcd_100k = tmp.join("vimwave_bench_100k.vcd");
    {
        let f = std::fs::File::create(&vcd_100k).expect("create 100k bench vcd");
        let mut w = BufWriter::with_capacity(256 * 1024, f);
        writeln!(w, "$timescale 1ns $end").unwrap();
        writeln!(w, "$scope module top $end").unwrap();
        writeln!(w, "$var wire 1 ! clk $end").unwrap();
        writeln!(w, "$var wire 1 \" valid $end").unwrap();
        writeln!(w, "$var wire 64 # seq $end").unwrap();
        writeln!(w, "$var wire 128 $ payload $end").unwrap();
        writeln!(w, "$upscope $end").unwrap();
        writeln!(w, "$enddefinitions $end").unwrap();
        writeln!(w, "#0\n0!\n0\"\nb0 #\nb0 $").unwrap();
        for c in 0u64..100_000 {
            let t_rise = c * 2 + 1;
            let t_fall = c * 2 + 2;
            writeln!(w, "#{t_rise}\n1!").unwrap();
            if c % 16 == 0 {
                writeln!(w, "1\"\nb{c:b} #\nb{c:b} $").unwrap();
            } else if c % 16 == 1 {
                writeln!(w, "0\"").unwrap();
            }
            writeln!(w, "#{t_fall}\n0!").unwrap();
        }
        w.flush().unwrap();
    }

    let mut eng = WaveformEngine::new();
    let t0 = Instant::now();
    let meta = eng.open(vcd_100k.to_str().unwrap()).expect("open 100k");
    let open_100k = t0.elapsed().as_secs_f64() * 1000.0;

    let hier = eng.hierarchy(None).unwrap();
    let ids: Vec<u32> = hier.signals.iter().map(|s| s.id).collect();
    let clk_id = hier.signals.iter().find(|s| s.name == "clk").unwrap().id;

    // Warm load so redraw/edge/measure/find reflect steady-state interactive latency
    let _ = eng.query_window(QueryWindowParams {
        signal_ids: ids.clone(),
        t_start: meta.time_min,
        t_end: meta.time_max,
        width: 120,
        formats: HashMap::new(),
    });

    let mut win_ms = Vec::with_capacity(20);
    for _ in 0..20 {
        let t = Instant::now();
        let _ = eng
            .query_window(QueryWindowParams {
                signal_ids: ids.clone(),
                t_start: meta.time_min,
                t_end: meta.time_max,
                width: 120,
                formats: HashMap::new(),
            })
            .unwrap();
        win_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut meas_ms = Vec::with_capacity(10);
    for _ in 0..10 {
        let t = Instant::now();
        let m = eng
            .measure(MeasureParams {
                t_a: meta.time_min,
                t_b: meta.time_max,
                clock_id: Some(clk_id),
            })
            .unwrap();
        assert_eq!(m.clock_cycles, Some(100_000));
        meas_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut edge_ms = Vec::with_capacity(100);
    for _ in 0..100 {
        let t = Instant::now();
        let e = eng
            .edge(EdgeParams {
                signal_id: clk_id,
                time: meta.time_max / 2,
                direction: "next".into(),
                kind: "rising".into(),
            })
            .unwrap();
        assert!(e.found);
        edge_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut find_ms = Vec::with_capacity(100);
    for _ in 0..100 {
        let t = Instant::now();
        let f = eng
            .find(FindParams {
                expr: "clk == 1 && valid == 1".into(),
                time: meta.time_max / 2,
                direction: "next".into(),
                preferred_ids: ids.clone(),
                formats: HashMap::new(),
            })
            .unwrap();
        assert!(f.found);
        find_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }
    let _ = std::fs::remove_file(&vcd_100k);

    // 2. 50k-signal / 506-scope SoC VCD
    let vcd_50k = tmp.join("vimwave_bench_50k.vcd");
    {
        let f = std::fs::File::create(&vcd_50k).expect("create 50k bench vcd");
        let mut w = BufWriter::with_capacity(512 * 1024, f);
        writeln!(w, "$timescale 1ns $end").unwrap();
        writeln!(w, "$scope module soc $end").unwrap();
        let mut sym_idx = 0usize;
        let mut next_sym = || {
            let mut n = sym_idx;
            sym_idx += 1;
            let mut s = String::new();
            loop {
                s.push((b'!' + (n % 94) as u8) as char);
                n /= 94;
                if n == 0 {
                    break;
                }
            }
            s
        };
        for cl in 0..5 {
            writeln!(w, "$scope module cluster_{cl} $end").unwrap();
            for ln in 0..100 {
                writeln!(w, "$scope module lane_{ln:03} $end").unwrap();
                for s in 0..100 {
                    let sym = next_sym();
                    let name = match s {
                        0 => "clk".to_string(),
                        1 => "valid".to_string(),
                        2 => "ready".to_string(),
                        3 => "order_price".to_string(),
                        _ => format!("sig_{s:03}"),
                    };
                    writeln!(w, "$var wire 8 {sym} {name} $end").unwrap();
                }
                writeln!(w, "$upscope $end").unwrap();
            }
            writeln!(w, "$upscope $end").unwrap();
        }
        writeln!(w, "$upscope $end").unwrap();
        writeln!(w, "$enddefinitions $end").unwrap();
        writeln!(w, "#0\n0!\n#10\n1!").unwrap();
        w.flush().unwrap();
    }

    let mut eng2 = WaveformEngine::new();
    let t0 = Instant::now();
    let _ = eng2.open(vcd_50k.to_str().unwrap()).expect("open 50k");
    let open_50k = t0.elapsed().as_secs_f64() * 1000.0;

    let mut scopes_ms = Vec::with_capacity(100);
    for _ in 0..100 {
        let t = Instant::now();
        let _ = eng2
            .scopes(ScopesParams {
                parent: Some("soc.cluster_2".into()),
                include_empty: false,
            })
            .unwrap();
        scopes_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }

    let mut search_ms = Vec::with_capacity(10);
    for _ in 0..10 {
        let t = Instant::now();
        let r = eng2
            .search_signals(SearchSignalsParams {
                query: "cluster_2 price".into(),
                scope_prefix: None,
                limit: Some(25),
            })
            .unwrap();
        assert_eq!(r.signals.len(), 25);
        search_ms.push(t.elapsed().as_secs_f64() * 1000.0);
    }
    let _ = std::fs::remove_file(&vcd_50k);

    println!("| Workload | Operation | Median Latency |");
    println!("| --- | --- | --- |");
    println!("| 100k-cycle / 200k-step VCD | `wave/open` | {} |", fmt_ms(open_100k));
    println!(
        "| 100k-cycle / 200k-step VCD | `wave/query_window` (4 tracks × 120 cols) | {} |",
        fmt_ms(median_ms(win_ms))
    );
    println!(
        "| 100k-cycle / 200k-step VCD | `wave/measure` (100k rising edges) | {} |",
        fmt_ms(median_ms(meas_ms))
    );
    println!(
        "| 100k-cycle / 200k-step VCD | `wave/edge` (midpoint rising edge) | {} |",
        fmt_ms(median_ms(edge_ms))
    );
    println!(
        "| 100k-cycle / 200k-step VCD | `wave/find` (`clk==1 && valid==1`) | {} |",
        fmt_ms(median_ms(find_ms))
    );
    println!("| 50k-signal / 506-scope SoC | `wave/open` (header + index) | {} |", fmt_ms(open_50k));
    println!(
        "| 50k-signal / 506-scope SoC | `wave/scopes` (child list) | {} |",
        fmt_ms(median_ms(scopes_ms))
    );
    println!(
        "| 50k-signal / 506-scope SoC | `wave/search_signals` (top-25 fuzzy) | {} |",
        fmt_ms(median_ms(search_ms))
    );
}

# Triển Khai & Biên Dịch Bot MT5 `QM5H_HybridEA v3.1`

## 1. Cấu trúc gói mã nguồn (`QM5H_MT5_Bot`)
```text
QM5H_MT5_Bot/
├── README_DEPLOY.md
├── Backtest_Reports/                  (Toàn bộ báo cáo MT5 HTML, ảnh PNG và deals CSV)
└── MQL5/
    ├── Experts/
    │   ├── QM5H_HybridEA.mq5          (Expert Advisor v3.1 — High-WR Engine A4 H1 Runner + Multi-Alpha/DCA)
    │   └── QM5H_HybridEA.ex5          (Bản đã biên dịch sạch 0 errors, 0 warnings)
    ├── Files/
    │   └── QM5H/
    │       ├── xauusd_hybrid_v1.bin   (Cấu hình 128B, CRC32 0x403D1F4F)
    │       └── rule_program_v1.qbc    (Bytecode Stack VM, CRC16 0x61D9)
    └── Include/
        └── QM5H/
            ├── CBinaryConfig.mqh      (Parser .bin/.qbc + CRC32/CRC16)
            ├── CQuantEstimators.mqh   (ER21, CHOP14, Session VWAP, PDH/PDL, Asian, BB-KC Squeeze, Kalman, Hurst, HMM, OU, BNS)
            ├── CGateRegister.mqh      (Thanh ghi 64-bit, Ensemble Regime, Session/Spread/Calendar)
            ├── CRiskTargeting.mqh     (Quarter-Kelly, Gold Tail-Floor DCA Sizing, Equity EMA20 Throttling, Daily Lock)
            ├── CSingleEngine.mqh      (A4 H1 Pullback/Don40 + Partial@0.75R + BE+0.06R + ATR2.5 Runner, A1/A2/A3)
            ├── CDcaEngine.mqh         (Anti-Knife VWAP/OU DCA, Time-Decay HJB Skew TP, Atomic Close)
            └── CHybridArbiter.mqh     (Hybrid Automaton, Weekend Gap Guard, H1 Runner Scheduler, QBC1 Stack VM)
```

## 2. Các bước cài đặt vào MetaTrader 5
1. Mở MetaTrader 5 → chọn `File` → `Open Data Folder`.
2. Toàn bộ `MQL5\` đã được đồng bộ sẵn sang Data Folder Exness và biên dịch thành `QM5H_HybridEA.ex5`.
3. Nếu chỉnh sửa mã nguồn, nhấn `F4` mở **MetaEditor**, mở `MQL5\Experts\QM5H_HybridEA.mq5` và nhấn `F7` (**Compile**).

## 3. Chế độ Mặc định Mới Nhất **`v3.1`** (`100% Lệnh Đơn Không DCA, WR > 65%–80%, x2.84/năm`)

### Chế độ A (Mặc định `v3.1`): **Engine A4 High-WR H1 Runner (`InpEnableA4_H1Runner = true`, `InpEnableB_VwapDca = false`)**
- **Chart khuyến nghị:** **`H1`** (`PERIOD_H1`) trên `XAUUSDc`, chạy được từ **`1,000 cent` (`$10`)** đến **`10,000 cent` (`$100`)** (khuyến nghị **`3,000–10,000 USC`** để kiểm soát DD tối ưu).
- **Thông số mặc định `v3.1`:** `InpA4RiskPct = 2.5%`, `InpA4MaxSLPrice = 45.0`, `InpA4PartialAtR = 0.75`, `InpA4PartialFrac = 0.35`, `InpA4BeAtR = 0.75`, `InpA4BePlusR = 0.06`, `InpA4BeOnBarClose = false`, `InpA4TrailAtrMult = 2.5`, `InpA4TrailStartR = 1.0`, `InpA4MaxHoldH1Bars = 140`.
- **Kết quả kiểm thử thực tế (`Exness-MT5Real37`, `Model=4: Every tick based on real ticks`):**
  - **`10,000 cent` (`100u`) — 1 năm (`2025.11.27 – 2026.11.27`, 90% real ticks):** **Lãi `+18,377.22 USC` (`+183.77%` = `x2.84`)**, **Pure Cycle WR `67.21%` / MT5 WR `80.58%`**, **`PF = 1.98`**, **Sharpe `5.54`**, **LR Corr `0.96`**, **Balance DD `11.63%` / Equity DD `19.51%`**.
  - **`1,000 cent` (`$10`) — 1 năm (`2025.11.27 – 2026.11.27`, 90% real ticks):** **Lãi `+1,756.92 USC` (`+175.69%` = `x2.76`)**, **Pure Cycle WR `65.57%` / MT5 WR `68.42%`**, **`PF = 2.06`**, **Sharpe `5.04`**, **Balance DD `9.39%` / Equity DD `19.70%`**.
  - **Kiểm chứng 3 năm (`2024.02 – 2026.11`):** `10,000 cent` đạt **`+16,578.06 USC` (`+165.78%` = `x2.66`)**, MT5 WR **`73.57%`**, **`PF 1.38`**, DD `40.94%`. `1,000 cent` đạt **`+1,770.51 USC` (`+177.05%` = `x2.77`)**, MT5 WR **`61.04%`**, **`PF 1.41`**, DD `64.47%` (do chạm sàn `0.01 lot` trong giai đoạn 2024 đi ngang).
  - *(Tuỳ chọn thuần 1-vào-1-ra không tách partial: đặt `InpA4PartialAtR = 0.0`, `InpA4PartialFrac = 0.0`, `InpA4BeAtR = 0.70`, `InpA4BeOnBarClose = true` → **100% Pure WR `64.75%`**, lãi `+171.65%`, `PF 1.82`.)*

### Chế độ B (`v2.5`): **An toàn biên độ thấp trên `M5` (`DD 6.90%`)**
- Đặt `InpEnableA4_H1Runner = false`, `InpEnableA1_Pullback = true`, `InpEnableB_VwapDca = true` trên chart `M5`. Kết quả 1 năm: `+6.10%`, WR `72.82%`, `PF 1.08`, Max DD `6.90%`.

# Báo Cáo Đầy Đủ `QM5H v3.1` — Lệnh Đơn Không DCA, Winrate `67%–80%`, `x2.84`/Năm & Test `1,000 Cent`

> [!IMPORTANT]
> **`QM5H v3.1`** cải tiến trực tiếp từ `v3.0` bằng **3 nâng cấp then chốt**: (1) siết trần SL `InpA4MaxSLPrice = 45.0` loại bỏ các kèo biến động cực đoan; (2) khóa bảo vệ hòa vốn `BE +0.06R` sớm tại `+0.75R`; (3) chốt sớm **`35%` tại `+0.75R`** và gồng **`65%` còn lại bằng ATR Trailing `2.5×ATR14`**. Nhờ đó cả **Winrate**, **Lợi nhuận**, **Profit Factor**, lẫn **Drawdown** đều vượt trội bản `v3.0` và chạy được trên vốn từ **`1,000 cent` (`$10`)**.

---

## 1. Bảng So Sánh Trực Tiếp `v3.1` vs `v3.0` (`Every Tick Based on Real Ticks`)

| Phiên bản & Vốn | Lãi ròng (`USC`) | % Tăng trưởng | Pure Cycle WR | MT5 Deal WR | PF | Sharpe | Bal DD Max | Eq DD Max |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`v3.1 P35` (`10k cent`, 1 Năm)** *(Mặc định)* | **`+18,377.22`** | **`+183.77%` (`x2.84`)** | **`67.21%`** (`82/122`) | **`80.58%`** (`166/206`) | **`1.98`** | **`5.54`** | **`11.63%`** | **`19.51%`** |
| **`v3.1` (`1,000 cent = $10`, 1 Năm)** | **`+1,756.92`** | **`+175.69%` (`x2.76`)** | **`65.57%`** (`80/122`) | **`68.42%`** (`91/133`) | **`2.06`** | **`5.04`** | **`9.39%`** | **`19.70%`** |
| **`v3.1 BE070` (`10k cent`, Thuần 1-ra-1, 1 Năm)** | `+17,164.63` | `+171.65%` (`x2.72`) | **`64.75%`** (`79/122`) | `64.75%` (`79/122`) | `1.82` | `4.40` | `15.97%` | `23.64%` |
| `v3.0 R25` (`10k cent`, bản cũ 1 Năm) | `+13,140.23` | `+131.40%` (`x2.31`) | `47.01%` | `47.01%` | `1.53` | `3.01` | `15.33%` | `20.30%` |
| **`v3.1 P35` (`10k cent`, 3 Năm `2024–2026`)** | **`+16,578.06`** | **`+165.78%` (`x2.66`)** | — | **`73.57%`** (`476/647`) | **`1.38`** | **`3.16`** | `38.19%` | `40.94%` |
| **`v3.1` (`1,000 cent`, 3 Năm `2024–2026`)** | **`+1,770.51`** | **`+177.05%` (`x2.77`)** | — | **`61.04%`** (`271/444`) | **`1.41`** | **`2.50`** | `63.55%` | `64.47%` |

---

## 2. Biểu Đồ Equity `v3.1` (`10k cent` 1Y, `1k cent` 1Y, `10k cent` 3Y, `1k cent` 3Y)

````carousel
![v3.1 Mặc định 10k cent 1 Năm (+183.77% = x2.84, MT5 WR 80.58%, LR Corr 0.96)](file:///C:/Users/admin/.gemini/antigravity/brain/3c0e7d40-ffbb-4acf-b304-2df332676361/QM5H_v31_P35_1Y_10k.png)
<!-- slide -->
![v3.1 Vốn 1,000 cent ($10) 1 Năm (+175.69% = x2.76, PF 2.06, Pure WR 65.57%)](file:///C:/Users/admin/.gemini/antigravity/brain/3c0e7d40-ffbb-4acf-b304-2df332676361/QM5H_v31_1Y_1kUSC.png)
<!-- slide -->
![v3.1 Thuần 1-ra-1 BE@0.70R 10k cent 1 Năm (+171.65% = x2.72, Pure WR 64.75%)](file:///C:/Users/admin/.gemini/antigravity/brain/3c0e7d40-ffbb-4acf-b304-2df332676361/QM5H_v31_BE070_1Y_10k.png)
<!-- slide -->
![v3.1 Kiểm chứng 3 Năm 10k cent (2024-2026, +165.78% = x2.66, MT5 WR 73.57%)](file:///C:/Users/admin/.gemini/antigravity/brain/3c0e7d40-ffbb-4acf-b304-2df332676361/QM5H_v31_P35_3Y_10k.png)
<!-- slide -->
![v3.1 Kiểm chứng 3 Năm 1,000 cent (2024-2026, +177.05% = x2.77, DD 2024 64.47%)](file:///C:/Users/admin/.gemini/antigravity/brain/3c0e7d40-ffbb-4acf-b304-2df332676361/QM5H_v31_P35_3Y_1kUSC.png)
````

---

## 3. Chi Tiết Từng Tháng (`2025.11 – 2026.11`, Đã Trừ Spread & Swap Thật)

| Tháng | `v3.1 10k` W/L (WR) | `v3.1 10k` PnL (`USC`) | `v3.1 10k` Số dư (`USC`) | `v3.1 1k` PnL (`USC`) | `v3.1 1k` Số dư (`USC`) |
| :---: | :---: | :---: | :---: | :---: | :---: |
| **2025.11** | `3/1` (`75.0%`) | `-53.32` | `9,946.68` | `-29.75` | `970.25` |
| **2025.12** | `15/4` (`78.9%`) | **`+1,485.14`** | `11,431.82` | **`+83.02`** | `1,053.27` |
| **2026.01** | `18/1` (`94.7%`) | **`+4,707.46`** | `16,139.28` | **`+551.70`** | `1,604.97` |
| **2026.02** | `9/3` (`75.0%`) | `-726.17` | `15,413.11` | `-116.35` | `1,488.63` |
| **2026.03** | `3/2` (`60.0%`) | **`+3,700.94`** | `19,114.04` | **`+471.05`** | `1,959.68` |
| **2026.04** | `15/5` (`75.0%`) | `-970.69` | `18,143.36` | `-77.01` | `1,882.67` |
| **2026.05** | `16/5` (`76.2%`) | `-652.55` | `17,490.81` | `-59.25` | `1,823.43` |
| **2026.06** | `14/2` (`87.5%`) | **`+3,396.71`** | `20,887.52` | **`+370.45`** | `2,193.88` |
| **2026.07** | `13/4` (`76.5%`) | `-654.20` | `20,233.32` | `-93.98` | `2,099.90` |
| **2026.08** | `20/2` (`90.9%`) | **`+2,542.18`** | `22,775.50` | **`+222.07`** | `2,321.97` |
| **2026.09** | `16/5` (`76.2%`) | **`+1,374.60`** | `24,150.10` | **`+77.00`** | `2,398.97` |
| **2026.10** | `11/6` (`64.7%`) | `-1,170.00` | `22,980.10` | `-81.10` | `2,317.87` |
| **2026.11** | `13/0` (`100.0%`) | **`+5,397.12`** | **`28,377.22` (`x2.84`)** | **`+439.05`** | **`2,756.92` (`x2.76`)** |

---

## 4. Đánh Giá Trung Thực Về Mức Vốn **`1,000 cent` (`$10 USD`)**

- **Chạy được thực tế và KHÔNG cháy** cả trong 1 năm (`+175.69%`, `PF 2.06`, DD `19.70%`) lẫn 3 năm (`+177.05%`, `PF 1.41`).
- **Điểm giới hạn của `1,000 cent` ở năm khó (`2024`):** Do lot tối thiểu của MT5 là `0.01`, trong năm 2024 khi tài khoản nhỏ hơn `1,000 USC`, mỗi lệnh SL `$35–$45` vẫn phải vào tối thiểu `0.01 lot` (tức rủi ro thực tế `3.5%–6%` thay vì `2.5%`), dẫn đến **Max Equity DD suốt 3 năm của `1,000 cent` lên tới `64.47%`** (`Balance` từng về `364 USC`) trước khi bật lại lên `2,770 USC`.
- **Khuyến nghị:** Dùng `1,000 cent` (`$10`) để **chạy thử nghiệm tiền thật cảm nhận bot rất tốt**, còn muốn tỷ lệ chia lot chuẩn xác với DD đẹp như báo cáo 3 năm thì nên từ **`3,000 – 10,000 cent` (`$30 – $100`)**.

---

## 5. Báo Cáo HTML & CSV Đầy Đủ Trong Workspace

- [QM5H_v31_P35_1Y_10k.htm](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_P35_1Y_10k.htm) | [QM5H_v31_P35_1Y_10k_deals.csv](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_P35_1Y_10k_deals.csv)
- [QM5H_v31_1Y_1kUSC.htm](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_1Y_1kUSC.htm) (`1,000 cent` 1 năm)
- [QM5H_v31_BE070_1Y_10k.htm](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_BE070_1Y_10k.htm) (thuần 1-ra-1 không partial)
- [QM5H_v31_P35_3Y_10k.htm](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_P35_3Y_10k.htm) & [QM5H_v31_P35_3Y_1kUSC.htm](file:///d:/DU_AN_THONG_MINH/QM5H_MT5_Bot/Backtest_Reports/QM5H_v31_P35_3Y_1kUSC.htm) (3 năm)

# Zero-DLL MT5 & MT4 Prop-Firm Trading Toolkit

**Live Showcase & Downloads:** [https://amine3068.github.io/mt5-prop-trading-toolkit/](https://amine3068.github.io/mt5-prop-trading-toolkit/)  
**Official MQL5 Storefront:** [Aminou Tcha Abi (`electron3068`)](https://www.mql5.com/en/users/electron3068/seller)

![Zero-DLL MT5 & MT4](https://img.shields.io/badge/Architecture-Zero%20DLL%20%7C%20Zero%20WebRequest-10b981)
![Platforms](https://img.shields.io/badge/Platforms-MetaTrader%205%20%26%20MetaTrader%204-38bdf8)
![Open Source](https://img.shields.io/badge/CodeBase%20.mq5%20%26%20Presets-MIT%20License-f59e0b)

A cohesive ecosystem of **7 MQL5 Market utilities & indicators (3 Free)**, **3 MIT open-source MQL5 CodeBase indicators (`.mq5`)**, **18 verified `.set` presets**, and **8 illustrated setup manuals** — built with zero DLL imports and zero `WebRequest()` calls.

> **Repository Scope:** This repository contains **only** the 3 open-source CodeBase `.mq5` source files (`open-source-mql5/`), 18 public `.set` preset files (`presets/`), showcase GIFs/screenshots, the client-side calculator engine (`assets/js/calc-engine.js`), and the static GitHub Pages site. Commercial MQL5 Market products are installed exclusively from MQL5 Market.

## 0. Free Interactive Browser Calculators & Guides (No Sign-Up)

- **[Prop-Firm Daily Drawdown & Consistency Calculator](https://amine3068.github.io/mt5-prop-trading-toolkit/prop-firm-drawdown-calculator.html)** — FTMO `Max(Bal, Eq)` daily loss, Static vs Trailing EOD vs High-Water Equity DD, 30% consistency rule, Kelly sizing & losing-streak odds.
- **[MT5 Lot Size, Margin Cap & 3-TP Split Calculator](https://amine3068.github.io/mt5-prop-trading-toolkit/mt5-lot-size-calculator.html)** — `XAUUSD`, `US100 (c=1)` vs `USTEC (c=20)`, FX, Silver & BTC with commissions, 1:30 Swing 95% margin cap, spread guard & micro-lot splits.
- **[Free MT4 <-> MT5 Local Trade Copier Guide & Normalizer](https://amine3068.github.io/mt5-prop-trading-toolkit/mt4-to-mt5-free-trade-copier.html)** — Interactive cross-broker contract normalizer + 4-step zero-DLL `FILE_COMMON` `RLY2` setup guide.

---

## 1. Free & Pro MQL5 Market Suite (Live Official Widgets)

### Session Killzones and Prop HUD (`MT5 Indicator` · `222760` · v1.10)
- Asia, London, NY & Overlap boxes with crisp outlines, 50% equilibrium midlines, and auto broker UTC offset.
- FTMO daily DD anchor (`Max(StartBal, StartEq)`), ADR(14)%, Spread/%ATR, native MT5 calendar countdown, and 4 non-repainting `iCustom()` buffers.
- [Setup & iCustom() Guide](https://www.mql5.com/en/blogs/post/787375) · [3 `.set` Presets](presets/222760/)

[![Session Killzones and Prop HUD](https://www.mql5.com/en/market/widget/222760/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222760)

### Relay MT4 Trade Copier Bridge (`MT4 Utility` · `222677` · RLY2 Bridge)
- Standalone MT4&harr;MT4 copier or native bidirectional MT4&harr;MT5 bridge paired with `Relay Prop Trade Copier (222653)`.
- 50 ms atomic `FILE_COMMON` IPC, FNV-1a checksum, automatic MT4 `"from #ticket"` partial-close remainder rebinding, and daily DD guard.
- [MT4&harr;MT5 Setup Guide](https://www.mql5.com/en/blogs/post/787327) · [2 `.set` Presets](presets/222677/)

[![Relay MT4 Trade Copier Bridge](https://www.mql5.com/en/market/widget/222677/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222677)

### QuickRisk Visual Lot Calculator (`MT5 Utility` · `222576` · v1.10)
- Draggable Entry/SL/TP chart lines with live lot sizing, commission accounting, 95% margin cap, multi-TP split, Auto-BE, and native news badge.
- [Setup Guide](https://www.mql5.com/en/blogs/post/787225) · [2 `.set` Presets](presets/222576/)

[![QuickRisk Visual Lot Calculator](https://www.mql5.com/en/market/widget/222576/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222576)

### Relay Prop Trade Copier (`MT5 Utility` · `222653` · RLY2)
- Multi-account MT5&harr;MT5 &amp; native MT4&harr;MT5 copier, Risk-Match-SL sizing, cross-broker contract normalization, FTMO DD fortress, and optional jitter hygiene.
- [Setup Guide](https://www.mql5.com/en/blogs/post/787298) · [3 `.set` Presets](presets/222653/)

[![Relay Prop Trade Copier](https://www.mql5.com/en/market/widget/222653/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222653)

### Caliber Trade Manager Pro (`MT5 Utility` · `222587`)
- Market, Pending &amp; visual OCO breakout brackets, 6 trailing modes, Auto-BE, 3-stage partial close, Stealth virtual SL + catastrophe hard SL.
- [Setup Guide](https://www.mql5.com/en/blogs/post/787243) · [3 `.set` Presets](presets/222587/)

[![Caliber Trade Manager Pro](https://www.mql5.com/en/market/widget/222587/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222587)

### DeskGuard Risk and Magic Ledger (`MT5 Utility` · `222503`)
- Static / Trailing Equity / Trailing EOD max DD guard, Monitor-Only or Active Protect, per-magic EA attribution &amp; kill-switch, native news guard.
- [Setup Guide](https://www.mql5.com/en/blogs/post/787188) · [3 `.set` Presets](presets/222503/)

[![DeskGuard Risk and Magic Ledger](https://www.mql5.com/en/market/widget/222503/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222503)

### Meridian Liquidity and Structure Engine (`MT5 Indicator` · `222545`)
- Non-repainting BSL/SSL sweeps, BOS/CHoCH, unmitigated FVGs, optional H4/D1 MTF bias filter, and 8 `iCustom()` buffers.
- [Setup Guide](https://www.mql5.com/en/blogs/post/787211) · [2 `.set` Presets](presets/222545/)

[![Meridian Liquidity and Structure Engine](https://www.mql5.com/en/market/widget/222545/mid?f=1&fw=html)](https://www.mql5.com/en/market/product/222545)

---

## 2. Open-Source MQL5 & MQL4 CodeBase Indicators (MIT)

| Indicator | MT5 Source / CodeBase | MT4 Source / CodeBase | Highlights |
|---|---|---|---|
| **Anchored Session VWAP Bands** | [`.mq5`](open-source-mql5/Anchored_Session_VWAP_Bands.mq5) · [#81751](https://www.mql5.com/en/code/81751) | [`.mq4`](open-source-mql4/Anchored_Session_VWAP_Bands_MT4.mq4) · [#81785](https://www.mql5.com/en/code/81785) | Anchor-shifted variance (no BTC/Gold cancellation), 4 UTC anchors, 5 `iCustom()` buffers |
| **MTF Trend & Vol Regime Matrix** | [`.mq5`](open-source-mql5/MTF_Trend_Volatility_Matrix.mq5) · [#81758](https://www.mql5.com/en/code/81758) | [`.mq4`](open-source-mql4/MTF_Trend_Volatility_Matrix_MT4.mq4) · [#81786](https://www.mql5.com/en/code/81786) | Closed-bar M5..D1 EMA/RSI/ATR percentile matrix, 3 `iCustom()` buffers |
| **ATR Chandelier Trailing Stop** | [`.mq5`](open-source-mql5/ATR_Chandelier_Trailing_Stop.mq5) · [#81760](https://www.mql5.com/en/code/81760) | [`.mq4`](open-source-mql4/ATR_Chandelier_Trailing_Stop_MT4.mq4) · [#81787](https://www.mql5.com/en/code/81787) | Zero-handle Wilder ATR, monotonic ratchet, flip dots, 5 `iCustom()` buffers |

---

## 3. Ready-to-Load `.set` Presets (18 Files)

Open the indicator/EA **Inputs** tab in MetaTrader &rarr; click **Load** &rarr; pick a preset inside [`presets/`](presets/):
- **MT5 products** (`222760`, `222576`, `222503`, `222587`, `222545`, `222653`): UTF-16LE with BOM.
- **MT4 product** (`222677`): ASCII without BOM.

---

## 4. Complete Pillar Workflow Guide

Read the full architecture &amp; workflow guide covering all 7 Market products: [Complete Prop-Firm MT5 & MT4 Toolkit Guide](https://www.mql5.com/en/blogs/post/787377).

---

*Risk Disclaimer: Trading leveraged financial instruments involves significant risk of loss. These tools are technical workflow utilities and do not constitute financial advice or guarantee trading results.*

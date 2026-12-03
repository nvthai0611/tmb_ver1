//+------------------------------------------------------------------+
//|                                                QM5H_HybridEA.mq5 |
//| QM5H v2.00 - Multi-Alpha (VWAP Pullback, Sweep, Squeeze) + DCA   |
//+------------------------------------------------------------------+
#property copyright "QM5H Quant Research Specification"
#property version   "2.00"
#property description "QM5H v2.00: ER/CHOP/VWAP Ensemble, Alpha A1/A2/A3, Partial TP1, Time-Stop & VWAP-DCA"
#property description "Loads 128B CRC32 binary preset (.bin) & QBC1 Rule VM bytecode (.qbc)"

#property tester_file "QM5H\\xauusd_hybrid_v1.bin"
#property tester_file "QM5H\\rule_program_v1.qbc"

#include <Trade\Trade.mqh>
#include <QM5H\CBinaryConfig.mqh>
#include <QM5H\CQuantEstimators.mqh>
#include <QM5H\CGateRegister.mqh>
#include <QM5H\CRiskTargeting.mqh>
#include <QM5H\CSingleEngine.mqh>
#include <QM5H\CDcaEngine.mqh>
#include <QM5H\CHybridArbiter.mqh>

//--- Inputs
input string          InpPresetRelPath       = "QM5H\\xauusd_hybrid_v1.bin"; // Binary Preset (.bin in MQL5\Files)
input string          InpBytecodeRelPath     = "QM5H\\rule_program_v1.qbc";  // QBC1 Rule VM Bytecode (.qbc)
input bool            InpStrictBinaryLoad    = false;                        // Fail OnInit if .bin/.qbc missing
input ENUM_TIMEFRAMES InpHigherTimeframe     = PERIOD_M15;                   // HTF Trend Alignment (M15 for M5 chart, H1 for M15)
input int             InpHtfFastEma          = 50;                           // HTF Fast EMA Period
input int             InpHtfSlowEma          = 200;                          // HTF Slow EMA Period

//--- Alpha Engine Toggles
input bool            InpEnableA4_H1Runner   = true;                         // Engine A4: H1 EMA20 Pullback + Donchian40 ATR Runner
input bool            InpEnableA1_Pullback   = false;                        // Engine A1: M5/M15 VWAP/Kalman Pullback
input bool            InpEnableA2_LiqSweep   = false;                        // Engine A2: Liquidity Sweep Reversal
input bool            InpEnableA3_Squeeze    = false;                        // Engine A3: BB-in-KC Squeeze Breakout
input bool            InpEnableB_VwapDca     = false;                        // Engine B: Anti-Knife VWAP/OU DCA

//--- Engine A4 H1 Trend Runner Settings
input double          InpA4RiskPct           = 2.5;                          // A4 Risk % per Trade
input double          InpA4TrailAtrMult      = 2.5;                          // A4 H1 Close ATR Trailing Multiplier
input double          InpA4TrailStartR       = 1.0;                          // A4 Start ATR Trail After R Multiple
input double          InpA4BeAtR             = 0.75;                         // A4 Move SL to BE+ After R (0 = off)
input double          InpA4BePlusR           = 0.06;                         // A4 Breakeven Offset in R Multiple
input bool            InpA4BeOnBarClose      = false;                        // A4 Arm BE Immediately on Tick (false) or H1 Close (true)
input double          InpA4PartialAtR        = 0.75;                         // A4 Partial Bank R (0 = full runner, no partial)
input double          InpA4PartialFrac       = 0.35;                         // A4 Partial Close Fraction (e.g. 0.35 = 35%)
input double          InpA4MaxSLPrice        = 45.0;                         // A4 Max SL Distance (Price Units)
input int             InpA4MaxHoldH1Bars     = 140;                          // A4 Max Hold H1 Bars (0 = unlimited)

//--- Multi-Tranche Exits & SL/TP
input double          InpSingleRiskCapPct    = 1.2;                          // Max Risk % per Directional Trade
input double          InpA1MaxER21           = 1.00;                         // Max ER21 for A1 Pullback (1.00 = no upper cap)
input double          InpMinSLPrice          = 6.0;                          // Min SL Distance (Price Units, XAUUSD)
input double          InpMaxSLPrice          = 24.0;                         // Max SL Distance (Tail Rejection)
input double          InpTp1RewardR          = 1.0;                          // Partial TP1 Trigger (R multiple)
input double          InpPartialCloseFrac    = 0.50;                         // Partial Close Fraction at TP1 (0.50 = 50%)
input double          InpTp2RewardR          = 2.4;                          // Final Runner TP2 (R multiple)
input int             InpSingleTimeStopBars  = 64;                           // Engine A Stagnation Time-Stop (bars, 0=off)

//--- DCA & Portfolio Protection
input double          InpDcaZEntryOverride   = 1.35;                         // DCA Entry VWAP Z-Score (0 = use .bin)
input double          InpDcaZStepOverride    = 0.55;                         // DCA Layer Z-Score Step (0 = use .bin)
input bool            InpPreferDcaInRange    = true;                         // Prioritize Engine B (DCA) in Range
input int             InpDcaMaxLayersCap     = 4;                            // Max DCA Layers Cap (<= 5)
input double          InpDcaHardCutPct       = 1.6;                          // Hard Equity Cut % for DCA Basket
input int             InpDcaTimeStopBars     = 96;                           // DCA Basket Max Hold Time-Stop (bars)
input double          InpMaxDailyLossPct     = 3.0;                          // Daily Drawdown Lock %
input double          InpMaxSpreadPrice      = 0.60;                         // Max Spread in Price Units (0 = use .bin)
input double          InpMinMarginLevelPct   = 180.0;                        // Projected Margin Level Floor (%)
input bool            InpUseSessionFilter    = true;                         // Enforce Session & Rollover Filter
input bool            InpUseNewsFilter       = true;                         // Enforce MT5 Economic Calendar Blackout
input ENUM_VM_MODE    InpVmMode              = VM_AUDIT_AND_SYMMETRIC;       // QBC1 VM Execution Mode
input ulong           InpMaxSlippagePts      = 250;                          // Deviation in Points (3-digit safe)
input bool            InpShowDashboard       = true;                         // Display Quant HUD on Chart

//--- Globals
CTrade           g_trade;
CBinaryConfig    g_binCfg;
CQuantEstimators g_est;
CGateRegister    g_gate;
CHybridArbiter   g_arbiter;

int      g_htf_fast_handle = INVALID_HANDLE;
int      g_htf_slow_handle = INVALID_HANDLE;
datetime g_last_bar_time   = 0;

bool FetchClosedRates(const int count, MqlRates &rates[])
  {
   ArraySetAsSeries(rates, false);
   int copied = CopyRates(_Symbol, PERIOD_CURRENT, 1, count, rates);
   return (copied == count);
  }

void UpdateDashboardHUD(void)
  {
   if(!InpShowDashboard)
      return;
   const SQuantMetrics m = g_est.Metrics();
   const SBinaryPreset cfg = g_binCfg.Preset();
   const SVMResult vm = g_arbiter.LastVMResult();

   string txt = StringFormat(
      "=== QM5H QUANT HYBRID [v2.00] ===\n"
      "Symbol: %s | Magic: %I64u | BinCRC: 0x%08X\n"
      "FSM: %s | TP1: %s | MaxLayers: %d | LossStreak: %d | Throttle: %.2fx\n"
      "DayPnL: %.2f%% | DailyLock: %s | Kill: %s\n"
      "Gate64: 0x%016I64X (%s)\n"
      "Ensemble-> RScore: %.2f | ER21: %.2f | CHOP14: %.1f | Hurst: %.3f | VR4: %.2f\n"
      "VWAP    -> Px=%.2f Std=%.2f Slope=%.2f Z=%.2f (Bars=%d)\n"
      "Pools   -> PDH=%.2f PDL=%.2f | AsianH=%.2f AsianL=%.2f (%s)\n"
      "Trend   -> ADX=%.1f (+DI=%.1f -DI=%.1f) | RSI=%.1f | Squeeze=%s VolZ=%.2f\n"
      "Kalman  -> FairPx=%.2f VelNorm=%.2f NIS=%.2f | OU_HL=%.1f DF=%.2f\n"
      "QBC1 VM -> Valid=%s Intent=%d Engine=%d\n",
      _Symbol, cfg.magic_number, cfg.crc32,
      g_arbiter.StateName(), (g_arbiter.IsTp1Banked() ? "BANKED" : "WAIT"),
      g_arbiter.EffectiveMaxLayers(), g_arbiter.LossStreak(), g_arbiter.CurrentThrottle(),
      g_arbiter.DailyPnLPct(), (g_arbiter.IsDailyLocked() ? "YES" : "NO"),
      (g_arbiter.IsKillTripped() ? "YES" : "NO"),
      g_gate.Value(), g_gate.GateSummaryString(),
      m.regime_score, m.er21, m.chop14, m.hurst_combined, m.variance_ratio,
      m.vwap, m.vwap_std, m.vwap_slope_norm, m.vwap_z, m.vwap_bars,
      m.pdh, m.pdl, m.asian_high, m.asian_low, (m.asian_valid ? "OK" : "WAIT"),
      m.adx, m.di_plus, m.di_minus, m.rsi, (m.bb_squeeze_recent ? "YES" : "NO"), m.vol_z,
      m.kalman_price, m.kalman_vel_norm, m.kalman_nis_chi2, m.ou_halflife, m.ou_df_tstat,
      (vm.valid ? "OK" : "OFF"), (int)vm.intent, (int)vm.engine
   );
   Comment(txt);
  }

int OnInit(void)
  {
   g_binCfg.InitDefaults(_Symbol);

   bool binOk = g_binCfg.LoadPreset(InpPresetRelPath);
   bool qbcOk = g_binCfg.LoadBytecode(InpBytecodeRelPath);

   if(InpStrictBinaryLoad && (!binOk || !qbcOk))
     {
      Print("[QM5H] Strict binary load failed. Check MQL5\\Files\\QM5H\\");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(!binOk)
     {
      Print("[QM5H] Using built-in fallback defaults (binary preset missing or invalid).");
      g_binCfg.OverrideSymbolIfEmpty(_Symbol);
     }

   const SBinaryPreset cfg = g_binCfg.Preset();
   g_trade.SetExpertMagicNumber(cfg.magic_number);
   g_trade.SetDeviationInPoints(InpMaxSlippagePts);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   g_htf_fast_handle = iMA(_Symbol, InpHigherTimeframe, InpHtfFastEma, 0, MODE_EMA, PRICE_CLOSE);
   g_htf_slow_handle = iMA(_Symbol, InpHigherTimeframe, InpHtfSlowEma, 0, MODE_EMA, PRICE_CLOSE);
   if(g_htf_fast_handle == INVALID_HANDLE || g_htf_slow_handle == INVALID_HANDLE)
     {
      Print("[QM5H] Failed to create HTF EMA indicator handles.");
      return INIT_FAILED;
     }

   g_arbiter.RehydrateFromTerminal(_Symbol, cfg, g_gate);
   g_last_bar_time = 0;

   PrintFormat("[QM5H v2.00] Initialized on %s (%s) | HTF=%s | State=%s",
               _Symbol, EnumToString(_Period), EnumToString(InpHigherTimeframe), g_arbiter.StateName());
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(g_htf_fast_handle != INVALID_HANDLE) IndicatorRelease(g_htf_fast_handle);
   if(g_htf_slow_handle != INVALID_HANDLE) IndicatorRelease(g_htf_slow_handle);
   Comment("");
  }

void OnTick(void)
  {
   const SBinaryPreset cfg = g_binCfg.Preset();

   ENUM_QM5H_FSM_STATE st = g_arbiter.State();
   if(st == FSM_SINGLE_ACTIVE || st == FSM_DCA_ACTIVE || st == FSM_DCA_FREEZE)
     {
      MqlRates guardRates[];
      if(FetchClosedRates(12, guardRates))
         g_arbiter.OnTickGuard(g_trade, _Symbol, cfg, guardRates, 12, g_est.Metrics(), g_gate,
                               InpTp1RewardR, InpPartialCloseFrac,
                               InpSingleTimeStopBars, InpDcaTimeStopBars,
                               InpDcaHardCutPct, InpMaxDailyLossPct,
                               InpA4PartialAtR, InpA4PartialFrac,
                               InpA4BeAtR, InpA4BePlusR, InpA4BeOnBarClose);
     }

   g_arbiter.OnH1RunnerStep(g_trade, g_binCfg, _Symbol, InpEnableA4_H1Runner,
                            InpA4RiskPct, InpA4TrailAtrMult, InpA4TrailStartR,
                            InpA4BeAtR, InpA4BePlusR,
                            InpA4MaxSLPrice, InpA4MaxHoldH1Bars, InpMinMarginLevelPct, g_gate);

   datetime barTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(barTime == 0 || barTime == g_last_bar_time)
      return;

   MqlRates rates[];
   int histCount = 260;
   if(!FetchClosedRates(histCount, rates))
      return;

   double emaFastBuf[], emaSlowBuf[];
   ArraySetAsSeries(emaFastBuf, true);
   ArraySetAsSeries(emaSlowBuf, true);
   if(CopyBuffer(g_htf_fast_handle, 0, 1, 2, emaFastBuf) != 2 ||
      CopyBuffer(g_htf_slow_handle, 0, 1, 1, emaSlowBuf) != 1)
      return;

   double htfClose = iClose(_Symbol, InpHigherTimeframe, 1);
   if(htfClose <= 0.0)
      return;

   double pdh = iHigh(_Symbol, PERIOD_D1, 1);
   double pdl = iLow(_Symbol, PERIOD_D1, 1);

   g_last_bar_time = barTime;

   g_est.UpdateOnNewBar(rates, histCount, emaFastBuf[0], emaFastBuf[1], emaSlowBuf[0],
                        htfClose, pdh, pdl, cfg, PERIOD_CURRENT);

   g_arbiter.OnNewBarStep(g_trade, g_binCfg, _Symbol, rates, histCount,
                          g_est.Metrics(), g_gate,
                          InpUseSessionFilter, InpUseNewsFilter,
                          InpMaxSpreadPrice, InpDcaZEntryOverride, InpDcaZStepOverride,
                          InpSingleRiskCapPct, InpMinSLPrice, InpMaxSLPrice,
                          InpTp2RewardR, InpDcaHardCutPct, InpDcaMaxLayersCap,
                          InpEnableA1_Pullback, InpEnableA2_LiqSweep,
                          InpEnableA3_Squeeze, InpEnableB_VwapDca,
                          InpPreferDcaInRange,
                          InpMinMarginLevelPct, InpVmMode, InpA1MaxER21);

   UpdateDashboardHUD();
  }
//+------------------------------------------------------------------+

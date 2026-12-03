//+------------------------------------------------------------------+
//|                                               CHybridArbiter.mqh |
//| QM5H v2.0 - Multi-Alpha Arbiter, QBC1 VM, Daily Lock & Throttle  |
//+------------------------------------------------------------------+
#ifndef __QM5H_CHYBRIDARBITER_MQH__
#define __QM5H_CHYBRIDARBITER_MQH__

#include <Trade\Trade.mqh>
#include "CBinaryConfig.mqh"
#include "CQuantEstimators.mqh"
#include "CGateRegister.mqh"
#include "CRiskTargeting.mqh"
#include "CSingleEngine.mqh"
#include "CDcaEngine.mqh"

enum ENUM_QM5H_FSM_STATE
  {
   FSM_IDLE          = 0,
   FSM_SINGLE_ACTIVE = 1,
   FSM_DCA_ACTIVE    = 2,
   FSM_DCA_FREEZE    = 3,
   FSM_COOLDOWN      = 4
  };

enum ENUM_VM_MODE
  {
   VM_AUDIT_AND_SYMMETRIC = 0,
   VM_STRICT_BYTECODE     = 1
  };

struct SVMResult
  {
   uchar intent;
   uchar engine;
   bool  valid;
  };

class CHybridArbiter
  {
private:
   ENUM_QM5H_FSM_STATE m_state;
   double   m_cycle_start_equity;
   double   m_day_start_equity;
   int      m_current_day_of_year;
   bool     m_daily_locked;
   double   m_eq_ema;
   int      m_loss_streak;
   datetime m_last_deal_time;

   double   m_single_init_sl_dist;
   double   m_single_max_r;
   bool     m_tp1_banked;
   bool     m_be_armed;
   bool     m_trail_active;
   bool     m_kill_tripped;
   int      m_cooldown_remaining;
   int      m_eff_max_layers;
   double   m_dca_base_lots;
   datetime m_last_mod_time;
   datetime m_last_tp_sync_time;
   datetime m_last_h1_runner_bar;
   ENUM_SINGLE_SUBENGINE m_active_sub_engine;
   SVMResult m_last_vm;

   double GetFeatureValue(const uchar fid, const SQuantMetrics &m, const double eqDDPct) const
     {
      switch((int)fid)
        {
         case FEAT_HURST:           return m.hurst_combined;
         case FEAT_VAR_RATIO:       return m.variance_ratio;
         case FEAT_KALMAN_VEL_NORM: return m.kalman_vel_norm;
         case FEAT_Z_SCORE:         return CDcaEngine::ActiveZScore(m);
         case FEAT_OU_HALFLIFE:     return m.ou_halflife;
         case FEAT_EWMA_VOL:        return m.ewma_vol_ann;
         case FEAT_EQUITY_DD_PCT:   return eqDDPct;
        }
      return 0.0;
     }

   void CheckDayRollover(void)
     {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      if(m_current_day_of_year != dt.day_of_year)
        {
         m_current_day_of_year = dt.day_of_year;
         m_day_start_equity    = AccountInfoDouble(ACCOUNT_EQUITY);
         m_daily_locked        = false;
        }
     }

public:
   CHybridArbiter(void)
     {
      m_state               = FSM_IDLE;
      m_cycle_start_equity  = 0.0;
      m_day_start_equity    = 0.0;
      m_current_day_of_year = -1;
      m_daily_locked        = false;
      m_eq_ema              = 0.0;
      m_loss_streak         = 0;
      m_last_deal_time      = 0;
      m_single_init_sl_dist = 0.0;
      m_single_max_r        = 0.0;
      m_tp1_banked          = false;
      m_be_armed            = false;
      m_trail_active        = false;
      m_kill_tripped        = false;
      m_cooldown_remaining  = 0;
      m_eff_max_layers      = 4;
      m_dca_base_lots       = 0.01;
      m_last_mod_time       = 0;
      m_last_tp_sync_time   = 0;
      m_last_h1_runner_bar  = 0;
      m_active_sub_engine   = SUB_NONE;
      ZeroMemory(m_last_vm);
     }

   ENUM_QM5H_FSM_STATE State(void) const { return m_state; }
   SVMResult LastVMResult(void) const    { return m_last_vm; }
   int EffectiveMaxLayers(void) const    { return m_eff_max_layers; }
   bool IsKillTripped(void) const        { return m_kill_tripped; }
   bool IsDailyLocked(void) const        { return m_daily_locked; }
   bool IsTp1Banked(void) const          { return m_tp1_banked; }
   int LossStreak(void) const            { return m_loss_streak; }

   double DailyPnLPct(void) const
     {
      if(m_day_start_equity <= 1e-6) return 0.0;
      return ((AccountInfoDouble(ACCOUNT_EQUITY) - m_day_start_equity) / m_day_start_equity) * 100.0;
     }

   double CurrentThrottle(void) const
     {
      return CRiskTargeting::EquityThrottleFactor(AccountInfoDouble(ACCOUNT_EQUITY), m_eq_ema, m_loss_streak);
     }

   string StateName(void) const
     {
      switch(m_state)
        {
         case FSM_IDLE:          return "IDLE";
         case FSM_SINGLE_ACTIVE: return "SINGLE_ACTIVE";
         case FSM_DCA_ACTIVE:    return "DCA_ACTIVE";
         case FSM_DCA_FREEZE:    return "DCA_FREEZE";
         case FSM_COOLDOWN:      return "COOLDOWN";
        }
      return "UNKNOWN";
     }

   SVMResult ExecuteRuleVM(const CBinaryConfig &binCfg, const uint regLow32,
                           const SQuantMetrics &m, const double eqDDPct)
     {
      SVMResult res;
      res.intent = 0;
      res.engine = 0;
      res.valid  = false;
      if(!binCfg.IsBytecodeLoaded())
         return res;

      int codeLen = binCfg.BytecodeLength();
      double dStack[32];
      ulong  uStack[32];
      int    sp = 0;
      int    pc = 0;
      int    steps = 0;

      while(pc >= 0 && pc < codeLen && steps < 512)
        {
         steps++;
         uchar op = binCfg.ReadCodeU8(pc);
         if(op == 0x01)
           {
            if(sp >= 32) return res;
            uStack[sp] = (ulong)regLow32;
            dStack[sp] = (double)regLow32;
            sp++;
            pc += 1;
           }
         else if(op == 0x02)
           {
            if(sp >= 32 || pc + 1 >= codeLen) return res;
            uchar fid = binCfg.ReadCodeU8(pc + 1);
            double fv = GetFeatureValue(fid, m, eqDDPct);
            dStack[sp] = fv;
            uStack[sp] = (ulong)fv;
            sp++;
            pc += 2;
           }
         else if(op == 0x03)
           {
            if(sp >= 32 || pc + 4 >= codeLen) return res;
            double fv = binCfg.ReadCodeF32LE(pc + 1);
            dStack[sp] = fv;
            uStack[sp] = 0;
            sp++;
            pc += 5;
           }
         else if(op == 0x04)
           {
            if(sp >= 32 || pc + 4 >= codeLen) return res;
            uint uv = binCfg.ReadCodeU32LE(pc + 1);
            uStack[sp] = (ulong)uv;
            dStack[sp] = (double)uv;
            sp++;
            pc += 5;
           }
         else if(op == 0x10)
           {
            if(sp < 2) return res;
            ulong b = uStack[--sp];
            ulong a = uStack[--sp];
            uStack[sp] = (a & b) & (ulong)0xFFFFFFFF;
            dStack[sp] = (double)uStack[sp];
            sp++;
            pc += 1;
           }
         else if(op == 0x11)
           {
            if(sp < 2) return res;
            ulong b = uStack[--sp];
            ulong a = uStack[--sp];
            ulong r = (a == b) ? (ulong)1 : (ulong)0;
            uStack[sp] = r;
            dStack[sp] = (double)r;
            sp++;
            pc += 1;
           }
         else if(op == 0x12)
           {
            if(sp < 2) return res;
            double b = dStack[--sp];
            double a = dStack[--sp];
            ulong r = (a > b) ? (ulong)1 : (ulong)0;
            uStack[sp] = r;
            dStack[sp] = (double)r;
            sp++;
            pc += 1;
           }
         else if(op == 0x13)
           {
            if(sp < 2) return res;
            double b = dStack[--sp];
            double a = dStack[--sp];
            ulong r = (a < b) ? (ulong)1 : (ulong)0;
            uStack[sp] = r;
            dStack[sp] = (double)r;
            sp++;
            pc += 1;
           }
         else if(op == 0x14)
           {
            if(sp < 2) return res;
            ulong b = uStack[--sp];
            ulong a = uStack[--sp];
            ulong r = (a != 0 && b != 0) ? (ulong)1 : (ulong)0;
            uStack[sp] = r;
            dStack[sp] = (double)r;
            sp++;
            pc += 1;
           }
         else if(op == 0x15)
           {
            if(sp < 2) return res;
            ulong b = uStack[--sp];
            ulong a = uStack[--sp];
            ulong r = (a != 0 || b != 0) ? (ulong)1 : (ulong)0;
            uStack[sp] = r;
            dStack[sp] = (double)r;
            sp++;
            pc += 1;
           }
         else if(op == 0x20)
           {
            if(sp < 1 || pc + 2 >= codeLen) return res;
            short rel = binCfg.ReadCodeI16LE(pc + 1);
            ulong cond = uStack[--sp];
            pc = (cond == 0) ? (pc + 3 + (int)rel) : (pc + 3);
           }
         else if(op == 0x21)
           {
            if(pc + 2 >= codeLen) return res;
            short rel = binCfg.ReadCodeI16LE(pc + 1);
            pc = pc + 3 + (int)rel;
           }
         else if(op == 0x30)
           {
            if(pc + 2 >= codeLen) return res;
            res.intent = binCfg.ReadCodeU8(pc + 1);
            res.engine = binCfg.ReadCodeU8(pc + 2);
            res.valid  = true;
            pc += 3;
           }
         else if(op == 0xFF)
           {
            break;
           }
         else
           {
            return res;
           }
        }
      m_last_vm = res;
      return res;
     }

   void RehydrateFromTerminal(const string sym, const SBinaryPreset &cfg, CGateRegister &gate)
     {
      CheckDayRollover();
      m_cycle_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
      m_eq_ema             = m_cycle_start_equity;

      bool hasA = CSingleEngine::HasOpenPosition(sym, cfg.magic_number);
      SBasketStats basket;
      CDcaEngine::GetBasketStats(sym, cfg.magic_number, basket);

      if(hasA)
        {
         m_state = FSM_SINGLE_ACTIVE;
         m_single_init_sl_dist = 0.0;
         m_single_max_r        = 0.0;
         m_tp1_banked          = false;
         m_active_sub_engine   = SUB_A1_VWAP_PULLBACK;
         CPositionInfo pos;
         for(int i = PositionsTotal() - 1; i >= 0; i--)
           {
            if(!pos.SelectByIndex(i)) continue;
            if(pos.Symbol() == sym && pos.Magic() == cfg.magic_number && StringFind(pos.Comment(), "QM5H_B_") != 0)
              {
               if(StringFind(pos.Comment(), "QM5H_A4") == 0 || pos.TakeProfit() <= 0.0)
                  m_active_sub_engine = SUB_A4_H1_RUNNER;
               bool isL = (pos.PositionType() == POSITION_TYPE_BUY);
               if(pos.StopLoss() > 0.0 && ((isL && pos.StopLoss() >= pos.PriceOpen()) || (!isL && pos.StopLoss() <= pos.PriceOpen())))
                 {
                  m_tp1_banked = true;
                  m_be_armed   = true;
                 }
               break;
              }
           }
         gate.SetArbiterFlags(true, false, false);
         gate.SetLayerCount(0);
        }
      else if(basket.layers > 0)
        {
         m_state = FSM_DCA_ACTIVE;
         m_eff_max_layers = MathMin((int)cfg.max_dca_layers, 4);
         gate.SetArbiterFlags(false, true, false);
         gate.SetLayerCount(basket.layers);
        }
      else
        {
         m_state = FSM_IDLE;
         gate.SetArbiterFlags(false, false, false);
         gate.SetLayerCount(0);
        }
     }

   void OnTickGuard(CTrade &trade, const string sym, const SBinaryPreset &cfg,
                    const MqlRates &rates[], const int count,
                    const SQuantMetrics &m, CGateRegister &gate,
                    const double tp1R, const double partialFrac,
                    const int singleTimeStopBars, const int dcaTimeStopBars,
                    const double maxDcaCutPct, const double maxDailyLossPct,
                    const double a4PartialAtR = 0.0, const double a4PartialFrac = 0.0,
                    const double a4BeAtR = 0.70, const double a4BePlusR = 0.06,
                    const bool a4BeOnBarClose = true)
     {
      CheckDayRollover();
      double eqNow = AccountInfoDouble(ACCOUNT_EQUITY);
      if(m_day_start_equity > 1e-6 && !m_daily_locked)
        {
         double dayDD = ((m_day_start_equity - eqNow) / m_day_start_equity) * 100.0;
         if(dayDD >= maxDailyLossPct)
           {
            m_daily_locked = true;
            PrintFormat("[DAILY CIRCUIT BREAKER] Daily DD=%.2f%% >= %.2f%% -> Locking new entries today",
                        dayDD, maxDailyLossPct);
           }
        }

      if(m_state == FSM_SINGLE_ACTIVE)
        {
         if(!CSingleEngine::HasOpenPosition(sym, cfg.magic_number))
           {
            CRiskTargeting::UpdateClosedTradeTelemetry(sym, cfg.magic_number, m_eq_ema, m_loss_streak, m_last_deal_time);
            if(m_active_sub_engine == SUB_A4_H1_RUNNER)
              {
               m_state              = FSM_IDLE;
               m_cooldown_remaining = 0;
              }
            else
              {
               int cdMult = (m_loss_streak >= 3) ? 4 : ((m_loss_streak == 2) ? 2 : 1);
               m_state              = FSM_COOLDOWN;
               m_cooldown_remaining = (int)cfg.cooldown_bars * cdMult;
              }
            m_active_sub_engine   = SUB_NONE;
            m_tp1_banked          = false;
            m_be_armed            = false;
            m_trail_active        = false;
            m_single_init_sl_dist = 0.0;
            m_single_max_r        = 0.0;
            gate.SetArbiterFlags(false, false, false);
            gate.SetExecFlags(false, false, false, m_kill_tripped, false, (CurrentThrottle() < 1.0), m_daily_locked);
            return;
           }
         if(m_active_sub_engine == SUB_A4_H1_RUNNER)
           {
            CSingleEngine::ManageA4Tick(trade, sym, cfg.magic_number, m_single_init_sl_dist,
                                        a4PartialAtR, a4PartialFrac, a4BeAtR, a4BePlusR, a4BeOnBarClose,
                                        m_single_max_r, m_tp1_banked, m_be_armed, m_last_mod_time);
            gate.SetExecFlags(m_be_armed, m_trail_active, false, m_kill_tripped, m_tp1_banked, false, m_daily_locked);
            return;
           }
         CSingleEngine::ManageOpenPosition_v2(trade, sym, cfg.magic_number, rates, count, m, cfg,
                                              tp1R, partialFrac, singleTimeStopBars,
                                              m_single_init_sl_dist, m_single_max_r,
                                              m_tp1_banked, m_be_armed, m_trail_active, m_last_mod_time);
         gate.SetExecFlags(m_be_armed, m_trail_active, false, m_kill_tripped, m_tp1_banked,
                           (CurrentThrottle() < 1.0), m_daily_locked);
         return;
        }

      if(m_state == FSM_DCA_ACTIVE || m_state == FSM_DCA_FREEZE)
        {
         SBasketStats basket;
         CDcaEngine::GetBasketStats(sym, cfg.magic_number, basket);
         gate.SetLayerCount(basket.layers);

         if(basket.layers == 0)
           {
            CRiskTargeting::UpdateClosedTradeTelemetry(sym, cfg.magic_number, m_eq_ema, m_loss_streak, m_last_deal_time);
            m_state              = FSM_COOLDOWN;
            m_cooldown_remaining = m_kill_tripped ? ((int)cfg.cooldown_bars * 6) : (int)cfg.cooldown_bars;
            gate.SetArbiterFlags(false, false, false);
            gate.SetExecFlags(false, false, false, m_kill_tripped, false, (CurrentThrottle() < 1.0), m_daily_locked);
            return;
           }

         double refEq = MathMax(1.0, m_cycle_start_equity);
         double ddPct = CRiskTargeting::CalcDrawdownPct(basket.floating_pnl, refEq);
         double cutEff = (maxDcaCutPct > 0.0) ? MathMin(cfg.hard_equity_cut_pct, maxDcaCutPct) : cfg.hard_equity_cut_pct;

         if(ddPct >= cutEff || (m_state == FSM_DCA_FREEZE && ddPct >= 0.65 * cutEff))
           {
            PrintFormat("[KILL SWITCH] Basket DD=%.2f%% (Freeze=%d, Cut=%.2f%%) -> Closing all Engine B positions",
                        ddPct, (m_state == FSM_DCA_FREEZE) ? 1 : 0, cutEff);
            if(CDcaEngine::CloseBasketAtomic(trade, sym, cfg.magic_number))
              {
               m_kill_tripped       = true;
               m_state              = FSM_COOLDOWN;
               m_cooldown_remaining = (int)cfg.cooldown_bars * 6;
               gate.SetArbiterFlags(false, false, false);
               gate.SetLayerCount(0);
               gate.SetExecFlags(false, false, false, true, false, true, m_daily_locked);
              }
            return;
           }

         // Weekend gap protection: close DCA basket before Friday close
         MqlDateTime dtNow;
         TimeToStruct(TimeCurrent(), dtNow);
         if(dtNow.day_of_week == 5 && dtNow.hour >= 20)
           {
            PrintFormat("[WEEKEND GUARD] Closing DCA basket before weekend gap (PnL=%.2f)", basket.floating_pnl);
            CDcaEngine::CloseBasketAtomic(trade, sym, cfg.magic_number);
            return;
           }

         // Basket Time-Stop: close stalled basket after N bars
         int bHeld = 0;
         if(basket.first_open_time > 0)
            bHeld = MathMax(0, Bars(sym, PERIOD_CURRENT, basket.first_open_time, TimeCurrent()) - 1);

         if(dcaTimeStopBars > 0 && basket.first_open_time > 0 && bHeld >= dcaTimeStopBars)
           {
            PrintFormat("[BASKET TIME-STOP] Closing stalled DCA basket after %d bars (PnL=%.2f)",
                        bHeld, basket.floating_pnl);
            CDcaEngine::CloseBasketAtomic(trade, sym, cfg.magic_number);
            return;
           }

         if(m.ready && count >= 5)
           {
            double devStd   = CDcaEngine::CalcDeviationScale(m);
            double targetTP = CDcaEngine::ComputeSkewedBasketTP(sym, basket, devStd, m, cfg, bHeld, dcaTimeStopBars);
            CDcaEngine::SyncBasketTP(trade, sym, cfg.magic_number, targetTP, m_last_tp_sync_time);

            double mark = (basket.dir == 1) ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);
            if(targetTP > 0.0 && ((basket.dir == 1 && mark >= targetTP) || (basket.dir == -1 && mark <= targetTP)))
               CDcaEngine::CloseBasketAtomic(trade, sym, cfg.magic_number);

            gate.SetExecFlags(false, false, (basket.layers >= 2), m_kill_tripped, false,
                              (CurrentThrottle() < 1.0), m_daily_locked);
           }
        }
     }

   void OnH1RunnerStep(CTrade &trade, const CBinaryConfig &binCfg, const string sym,
                       const bool enableA4, const double a4RiskPct,
                       const double trailAtrMult, const double trailStartR,
                       const double beAtR, const double bePlusR,
                       const double maxSLPrice, const int maxHoldH1Bars,
                       const double minMarginLevelPct, CGateRegister &gate)
     {
      if(!enableA4)
         return;
      datetime h1t = iTime(sym, PERIOD_H1, 0);
      if(h1t == 0 || h1t == m_last_h1_runner_bar)
         return;
      m_last_h1_runner_bar = h1t;

      CheckDayRollover();
      const SBinaryPreset cfg = binCfg.Preset();

      if(m_state == FSM_SINGLE_ACTIVE && m_active_sub_engine == SUB_A4_H1_RUNNER)
        {
         CSingleEngine::ManageOpenPosition_H1Runner(trade, sym, cfg.magic_number,
                                                    trailAtrMult, trailStartR,
                                                    beAtR, bePlusR, maxHoldH1Bars,
                                                    m_single_init_sl_dist, m_single_max_r,
                                                    m_be_armed, m_trail_active);
         if(!CSingleEngine::HasOpenPosition(sym, cfg.magic_number))
           {
            m_state               = FSM_IDLE;
            m_active_sub_engine   = SUB_NONE;
            m_trail_active        = false;
            m_single_init_sl_dist = 0.0;
            m_single_max_r        = 0.0;
            gate.SetArbiterFlags(false, false, false);
           }
         else
            return;
        }

      if(m_state != FSM_IDLE || m_daily_locked)
         return;

      bool a4L = false, a4S = false;
      double rawSL = 0.0, h1Atr = 0.0;
      if(!CSingleEngine::EvaluateA4_H1Runner(sym, a4L, a4S, rawSL, h1Atr))
         return;

      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      long stopsPts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double minBrokerDist = (stopsPts + 5) * pt + (ask - bid);

      double entryPx = a4L ? ask : bid;
      double slDist  = a4L ? (entryPx - rawSL) : (rawSL - entryPx);
      if(slDist < MathMax(2.0, minBrokerDist) || slDist > maxSLPrice)
         return;

      double slNorm = NormalizeDouble(a4L ? (entryPx - slDist) : (entryPx + slDist), digits);
      double eq     = AccountInfoDouble(ACCOUNT_EQUITY);
      double usdPerLotPerDollar = CRiskTargeting::TickValuePerPriceUnit(sym);
      double riskUSD = eq * (a4RiskPct / 100.0);
      double lots    = CRiskTargeting::NormalizeLot(sym, riskUSD / MathMax(1e-6, slDist * usdPerLotPerDollar));
      ENUM_ORDER_TYPE ot = a4L ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

      if(lots > 0.0 && CRiskTargeting::CheckProjectedMarginOK(sym, ot, lots, entryPx, minMarginLevelPct))
        {
         if(CSingleEngine::OpenSubOrder(trade, sym, SUB_A4_H1_RUNNER, a4L, lots, slNorm, 0.0))
           {
            m_state               = FSM_SINGLE_ACTIVE;
            m_active_sub_engine   = SUB_A4_H1_RUNNER;
            m_single_init_sl_dist = slDist;
            m_single_max_r        = 0.0;
            m_tp1_banked          = false;
            m_be_armed            = false;
            m_trail_active        = false;
            m_cycle_start_equity  = eq;
            gate.SetArbiterFlags(true, false, false);
            PrintFormat("[SUB-4 H1 %s] Lots=%.2f SL=%.2f (Dist=%.2f) | Equity=%.2f Risk=%.1f%%",
                        a4L ? "BUY" : "SELL", lots, slNorm, slDist, eq, a4RiskPct);
           }
        }
     }

   void OnNewBarStep(CTrade &trade, const CBinaryConfig &binCfg, const string sym,
                     const MqlRates &rates[], const int count,
                     const SQuantMetrics &m, CGateRegister &gate,
                     const bool useSessionFilter, const bool useNewsFilter,
                     const double maxSpreadPrice, const double dcaZEntryOverride, const double dcaZStepOverride,
                     const double riskCapPct, const double minSLPrice, const double maxSLPrice,
                     const double tp2RROverride, const double maxDcaCutPct, const int maxDcaLayersCap,
                     const bool enableA1, const bool enableA2, const bool enableA3, const bool enableB,
                     const bool preferDcaInRange,
                     const double minMarginLevelPct, const ENUM_VM_MODE vmMode,
                     const double a1MaxEr21 = 1.0)
     {
      CheckDayRollover();
      const SBinaryPreset cfg = binCfg.Preset();
      CRiskTargeting::UpdateClosedTradeTelemetry(sym, cfg.magic_number, m_eq_ema, m_loss_streak, m_last_deal_time);
      double throttle = CurrentThrottle();

      if(m_state == FSM_COOLDOWN)
        {
         m_cooldown_remaining--;
         if(m_cooldown_remaining <= 0)
           {
            m_state        = FSM_IDLE;
            m_kill_tripped = false;
           }
        }

      // 1. Evaluate Alpha Sub-Engines A1, A2, A3
      bool a1L = false, a1S = false;
      if(enableA1) CSingleEngine::EvaluateA1_VWAPPullback(rates, count, m, a1L, a1S, a1MaxEr21);

      bool a2L = false, a2S = false;
      double sweepExt = 0.0;
      if(enableA2) CSingleEngine::EvaluateA2_LiquiditySweep(rates, count, m, a2L, a2S, sweepExt);

      bool a3L = false, a3S = false;
      if(enableA3) CSingleEngine::EvaluateA3_SqueezeBreakout(rates, count, m, a3L, a3S);

      bool anySigL = a2L || a1L || a3L;
      bool anySigS = a2S || a1S || a3S;

      SBasketStats basket;
      CDcaEngine::GetBasketStats(sym, cfg.magic_number, basket);
      double devStd = (m.ready && count >= 5) ? CDcaEngine::CalcDeviationScale(m) : 1.0;

      if(m_state == FSM_IDLE)
        {
         m_cycle_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
         m_dca_base_lots = CRiskTargeting::CalcDcaBaseLots(sym, devStd, m_cycle_start_equity, m, cfg,
                                                           maxDcaCutPct, maxDcaLayersCap, throttle, m_eff_max_layers);
        }

      bool sigDcaL = false, sigDcaS = false;
      if(enableB)
         CDcaEngine::EvaluateSignals(sym, rates, count, m, cfg, basket, m_eff_max_layers, devStd,
                                     dcaZEntryOverride, dcaZStepOverride, sigDcaL, sigDcaS);

      // 2. Check Drawdown & Margin
      double floatPnL = CRiskTargeting::CalcFloatingPnLByPrefix(sym, cfg.magic_number, "");
      double cutEff   = (maxDcaCutPct > 0.0) ? MathMin(cfg.hard_equity_cut_pct, maxDcaCutPct) : cfg.hard_equity_cut_pct;
      double ddPct    = CRiskTargeting::CalcDrawdownPct(floatPnL, MathMax(1.0, m_cycle_start_equity));
      bool ddOk       = (ddPct < cutEff);
      bool cdOk       = (m_state != FSM_COOLDOWN);

      double testLots = MathMax(SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), m_dca_base_lots);
      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      bool marginOk = CRiskTargeting::CheckProjectedMarginOK(sym, ORDER_TYPE_BUY, testLots, ask, minMarginLevelPct);

      // 3. Update 64-bit GateRegister
      gate.UpdateAll(m, cfg, sym, marginOk, ddOk, cdOk, !m_daily_locked,
                     useSessionFilter, useNewsFilter, maxSpreadPrice,
                     anySigL, anySigS, sigDcaL, sigDcaS);
      gate.SetLayerCount(basket.layers);
      gate.SetExecFlags(m_be_armed, m_trail_active, (basket.layers >= 2),
                        m_kill_tripped, m_tp1_banked, (throttle < 1.0), m_daily_locked);

      // 4. Execute QBC1 Stack VM
      SVMResult vmRes = ExecuteRuleVM(binCfg, gate.Low32(), m, ddPct);

      // 5. Manage active DCA basket additions (relaxed freeze only on extreme breakout/shock)
      if(m_state == FSM_DCA_ACTIVE || m_state == FSM_DCA_FREEZE)
        {
         bool freezeNow = (!gate.HasBit(BIT_GATE_VOL_NORMAL)) ||
                          (!gate.HasBit(BIT_GATE_NEWS_CLEAR)) ||
                          (m.er21 > 0.52) || (m.adx > 36.0) ||
                          (MathAbs(m.vwap_slope_norm) > 0.75);
         m_state = freezeNow ? FSM_DCA_FREEZE : FSM_DCA_ACTIVE;
         gate.SetArbiterFlags(false, true, freezeNow);

         if(m_state == FSM_DCA_ACTIVE && enableB && ((cfg.flags & (1 << 1)) != 0) &&
            gate.HasBit(BIT_GATE_SPREAD_OK) && gate.HasBit(BIT_GATE_MARGIN_OK) &&
            !m_daily_locked)
           {
            if((basket.dir == 1 && sigDcaL) || (basket.dir == -1 && sigDcaS))
              {
               bool isL = (basket.dir == 1);
               if(CDcaEngine::OpenLayer(trade, sym, isL, basket.layers, m_dca_base_lots, cfg))
                  PrintFormat("[DCA ADD] Layer=%d | VWAP_Z=%.2f | Reg=0x%I64X",
                              basket.layers, CDcaEngine::ActiveZScore(m), gate.Value());
              }
           }
         return;
        }

      if(m_state != FSM_IDLE || m_daily_locked)
         return;

      bool opsReady = ((gate.Value() & cfg.gate_required_mask) == cfg.gate_required_mask);
      if(!opsReady)
         return;

      bool engineAEnabled = ((cfg.flags & (1 << 0)) != 0);
      bool engineBEnabled = enableB && ((cfg.flags & (1 << 1)) != 0);

      bool strongHtfUp   = (m.htf_close > m.htf_ema_fast && m.htf_ema_fast >= m.htf_ema_fast_prev && m.adx >= 22.0 && m.di_plus > m.di_minus) ||
                           (m.cusum_pos > 3.5 && m.vwap_slope_norm > 0.25);
      bool strongHtfDown = (m.htf_close < m.htf_ema_fast && m.htf_ema_fast <= m.htf_ema_fast_prev && m.adx >= 22.0 && m.di_minus > m.di_plus) ||
                           (m.cusum_pos > 3.5 && m.vwap_slope_norm < -0.25);

      MqlDateTime dtBar;
      TimeToStruct(TimeCurrent(), dtBar);
      bool dcaFriBlocked = (dtBar.day_of_week == 5 && dtBar.hour >= 13);

      bool wantDcaL = false, wantDcaS = false;
      if(dcaFriBlocked)
        {
         wantDcaL = false;
         wantDcaS = false;
        }
      else if(vmMode == VM_STRICT_BYTECODE)
        {
         wantDcaL = (vmRes.valid && vmRes.engine == 2 && vmRes.intent == 1 && !strongHtfDown);
         wantDcaS = (vmRes.valid && vmRes.engine == 2 && vmRes.intent == 2 && !strongHtfUp);
        }
      else
        {
         wantDcaL = gate.HasBit(BIT_REGIME_MR) && gate.HasBit(BIT_OU_HALFLIFE_VALID) && gate.HasBit(BIT_SIG_DCA_LONG) && !strongHtfDown;
         wantDcaS = gate.HasBit(BIT_REGIME_MR) && gate.HasBit(BIT_OU_HALFLIFE_VALID) && gate.HasBit(BIT_SIG_DCA_SHORT) && !strongHtfUp;
        }

      // When market is rotational (ER <= 0.30 & CHOP >= 48), let Engine B (DCA) take priority
      bool rangeFirst = preferDcaInRange && (m.er21 <= 0.30) && (m.chop14 >= 48.0);
      if(rangeFirst && engineBEnabled && (wantDcaL || wantDcaS))
        {
         bool isLong = wantDcaL;
         double px = isLong ? SymbolInfoDouble(sym, SYMBOL_ASK) : SymbolInfoDouble(sym, SYMBOL_BID);
         ENUM_ORDER_TYPE ot = isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         if(m_dca_base_lots > 0.0 && CRiskTargeting::CheckProjectedMarginOK(sym, ot, m_dca_base_lots, px, minMarginLevelPct))
           {
            if(CDcaEngine::OpenLayer(trade, sym, isLong, 0, m_dca_base_lots, cfg))
              {
               m_state              = FSM_DCA_ACTIVE;
               m_cycle_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
               gate.SetArbiterFlags(false, true, false);
               gate.SetLayerCount(1);
               PrintFormat("[ENGINE B L0 %s] Lots=%.2f VWAP_Z=%.2f HL=%.1f | CHOP=%.1f ER=%.2f",
                           isLong ? "BUY" : "SELL", m_dca_base_lots, CDcaEngine::ActiveZScore(m),
                           m.ou_halflife, m.chop14, m.er21);
               return;
              }
           }
        }

      // Directional Alpha Selection: A1 (strict HTF aligned VWAP Pullback) -> A2 -> A3
      ENUM_SINGLE_SUBENGINE chosenSub = SUB_NONE;
      bool chosenLong = false;
      double chosenExt = 0.0;

      if(vmMode == VM_STRICT_BYTECODE)
        {
         if(vmRes.valid && vmRes.engine == 1 && vmRes.intent != 0)
           {
            chosenSub  = SUB_A1_VWAP_PULLBACK;
            chosenLong = (vmRes.intent == 1);
           }
        }
      else if(engineAEnabled)
        {
         if((a1L && gate.HasBit(BIT_REGIME_HTF_BULL)) || (a1S && gate.HasBit(BIT_REGIME_HTF_BEAR)))
           {
            chosenSub  = SUB_A1_VWAP_PULLBACK;
            chosenLong = a1L;
           }
         else if(a2L || a2S)
           {
            chosenSub  = SUB_A2_LIQ_SWEEP;
            chosenLong = a2L;
            chosenExt  = sweepExt;
           }
         else if(a3L || a3S)
           {
            chosenSub  = SUB_A3_SQUEEZE_BO;
            chosenLong = a3L;
           }
        }

      if(chosenSub != SUB_NONE)
        {
         double sl = 0.0, tp = 0.0, slDist = 0.0;
         if(CSingleEngine::ComputeSLTP_v2(sym, rates, count, chosenSub, chosenLong, chosenExt,
                                          m, cfg, minSLPrice, maxSLPrice, tp2RROverride, sl, tp, slDist))
           {
            double eq   = AccountInfoDouble(ACCOUNT_EQUITY);
            double lots = CRiskTargeting::CalcSingleOrderLots(sym, slDist, eq, m, cfg, riskCapPct, throttle);
            double px   = chosenLong ? SymbolInfoDouble(sym, SYMBOL_ASK) : SymbolInfoDouble(sym, SYMBOL_BID);
            ENUM_ORDER_TYPE ot = chosenLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            if(lots > 0.0 && CRiskTargeting::CheckProjectedMarginOK(sym, ot, lots, px, minMarginLevelPct))
              {
               if(CSingleEngine::OpenSubOrder(trade, sym, chosenSub, chosenLong, lots, sl, tp))
                 {
                  m_state               = FSM_SINGLE_ACTIVE;
                  m_active_sub_engine   = chosenSub;
                  m_single_init_sl_dist = slDist;
                  m_single_max_r        = 0.0;
                  m_tp1_banked          = false;
                  m_be_armed            = false;
                  m_trail_active        = false;
                  m_cycle_start_equity  = eq;
                  gate.SetArbiterFlags(true, false, false);
                  PrintFormat("[SUB-%d %s] Lots=%.2f SL=%.2f TP2=%.2f | RScore=%.2f ER=%.2f CHOP=%.1f | Thr=%.2fx",
                              (int)chosenSub, chosenLong ? "BUY" : "SELL", lots, sl, tp,
                              m.regime_score, m.er21, m.chop14, throttle);
                 }
              }
           }
         return;
        }

      // Fallback Engine B: Flat VWAP / OU Mean-Reversion DCA Layer 0
      if(engineBEnabled && (wantDcaL || wantDcaS))
        {
         bool isLong = wantDcaL;
         double px = isLong ? SymbolInfoDouble(sym, SYMBOL_ASK) : SymbolInfoDouble(sym, SYMBOL_BID);
         ENUM_ORDER_TYPE ot = isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         if(m_dca_base_lots > 0.0 && CRiskTargeting::CheckProjectedMarginOK(sym, ot, m_dca_base_lots, px, minMarginLevelPct))
           {
            if(CDcaEngine::OpenLayer(trade, sym, isLong, 0, m_dca_base_lots, cfg))
              {
               m_state              = FSM_DCA_ACTIVE;
               m_cycle_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
               gate.SetArbiterFlags(false, true, false);
               gate.SetLayerCount(1);
               PrintFormat("[ENGINE B L0 %s] Lots=%.2f VWAP_Z=%.2f HL=%.1f | CHOP=%.1f ER=%.2f",
                           isLong ? "BUY" : "SELL", m_dca_base_lots, CDcaEngine::ActiveZScore(m),
                           m.ou_halflife, m.chop14, m.er21);
              }
           }
        }
     }
  };

#endif // __QM5H_CHYBRIDARBITER_MQH__

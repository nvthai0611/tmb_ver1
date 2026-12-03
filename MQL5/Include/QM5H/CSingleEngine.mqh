//+------------------------------------------------------------------+
//|                                                CSingleEngine.mqh |
//| QM5H v2.0 - Engines A1/A2/A3 + Partial TP1 + Runner + Time-Stop  |
//+------------------------------------------------------------------+
#ifndef __QM5H_CSINGLEENGINE_MQH__
#define __QM5H_CSINGLEENGINE_MQH__

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "CBinaryConfig.mqh"
#include "CQuantEstimators.mqh"
#include "CRiskTargeting.mqh"

enum ENUM_SINGLE_SUBENGINE
  {
   SUB_NONE = 0,
   SUB_A1_VWAP_PULLBACK = 1,
   SUB_A2_LIQ_SWEEP     = 2,
   SUB_A3_SQUEEZE_BO    = 3,
   SUB_A4_H1_RUNNER     = 4
  };

class CSingleEngine
  {
private:
   static bool CheckSweepPair(const MqlRates &curr, const MqlRates &prev,
                              const double poolLevel, const double atr,
                              const bool checkHigh, double &ioExtreme)
     {
      if(poolLevel <= 0.0)
         return false;
      double minPierce = 0.15 * atr;
      if(checkHigh)
        {
         double currRange = MathMax(1e-9, curr.high - curr.low);
         double upperWick = curr.high - MathMax(curr.open, curr.close);
         bool currSweepReject = (curr.high > poolLevel + minPierce) &&
                                (curr.close < poolLevel) &&
                                ((curr.close < curr.open && (upperWick / currRange) >= 0.35) ||
                                 ((upperWick / currRange) >= 0.50));
         bool twoBarEngulf = (prev.high > poolLevel + minPierce) &&
                             (curr.close < prev.low) &&
                             (curr.close < poolLevel) &&
                             (curr.close < curr.open);
         if(currSweepReject || twoBarEngulf)
           {
            ioExtreme = MathMax(curr.high, prev.high);
            return true;
           }
        }
      else
        {
         double currRange = MathMax(1e-9, curr.high - curr.low);
         double lowerWick = MathMin(curr.open, curr.close) - curr.low;
         bool currSweepReject = (curr.low < poolLevel - minPierce) &&
                                (curr.close > poolLevel) &&
                                ((curr.close > curr.open && (lowerWick / currRange) >= 0.35) ||
                                 ((lowerWick / currRange) >= 0.50));
         bool twoBarEngulf = (prev.low < poolLevel - minPierce) &&
                             (curr.close > prev.high) &&
                             (curr.close > poolLevel) &&
                             (curr.close > curr.open);
         if(currSweepReject || twoBarEngulf)
           {
            ioExtreme = MathMin(curr.low, prev.low);
            return true;
           }
        }
      return false;
     }

public:
   // Engine A1: Session VWAP + Kalman Trend Pullback Continuation
   static void EvaluateA1_VWAPPullback(const MqlRates &rates[], const int count,
                                       const SQuantMetrics &m,
                                       bool &outLong, bool &outShort,
                                       const double maxEr21 = 1.0)
     {
      outLong  = false;
      outShort = false;
      if(!m.ready || count < 10)
         return;
      if(maxEr21 > 0.0 && m.er21 > maxEr21)
         return;

      int last = count - 1;
      int prev = count - 2;
      double atr = MathMax(1e-6, m.atr14);
      double anchor = (m.vwap_bars >= 6) ? m.vwap : m.kalman_price;
      double bandW  = (m.vwap_bars >= 6) ? MathMax(m.vwap_std, 0.6 * atr) : atr;

      bool pullLong = false, pullShort = false;
      int startBar = MathMax(0, count - 4);
      for(int i = startBar; i <= last; i++)
        {
         if(rates[i].low <= MathMax(anchor, m.kalman_price) + 0.25 * atr &&
            rates[i].low >= anchor - 1.35 * bandW)
            pullLong = true;
         if(rates[i].high >= MathMin(anchor, m.kalman_price) - 0.25 * atr &&
            rates[i].high <= anchor + 1.35 * bandW)
            pullShort = true;
        }

      bool bullOk = (m.regime_score >= 0.15 || m.er21 >= 0.26) &&
                    (m.adx >= 22.0) && (m.di_plus > m.di_minus) &&
                    (m.vwap_slope_norm > 0.04) && (m.kalman_vel > 0.0) &&
                    (m.rsi > 46.0 && m.rsi < 68.0) &&
                    (rates[last].close > rates[last].open) &&
                    (rates[last].close > rates[prev].close) &&
                    (rates[last].close > anchor);

      bool bearOk = (m.regime_score >= 0.15 || m.er21 >= 0.26) &&
                    (m.adx >= 22.0) && (m.di_minus > m.di_plus) &&
                    (m.vwap_slope_norm < -0.04) && (m.kalman_vel < 0.0) &&
                    (m.rsi < 54.0 && m.rsi > 32.0) &&
                    (rates[last].close < rates[last].open) &&
                    (rates[last].close < rates[prev].close) &&
                    (rates[last].close < anchor);

      outLong  = pullLong  && bullOk;
      outShort = pullShort && bearOk;
     }

   // Engine A2: Institutional Liquidity Sweep & Displacement Reversal
   static void EvaluateA2_LiquiditySweep(const MqlRates &rates[], const int count,
                                         const SQuantMetrics &m,
                                         bool &outLong, bool &outShort,
                                         double &outSweepExtreme)
     {
      outLong  = false;
      outShort = false;
      outSweepExtreme = 0.0;
      if(!m.ready || count < 25)
         return;

      // Avoid fading directional trend / breakout conditions
      if(m.er21 > 0.36 || m.chop14 < 46.0 || m.adx > 32.0)
         return;

      int last = count - 1;
      int prev = count - 2;
      double atr = MathMax(1e-6, m.atr14);

      double extL = 0.0, extS = 0.0;
      bool htfBullBias = (m.htf_close > m.htf_ema_fast) && (m.htf_ema_fast >= m.htf_ema_fast_prev) && (m.adx >= 20.0);
      bool htfBearBias = (m.htf_close < m.htf_ema_fast) && (m.htf_ema_fast <= m.htf_ema_fast_prev) && (m.adx >= 20.0);

      // Institutional pools only (PDH/PDL & Asian High/Low) + RSI exhaustion guard
      bool sweepL = !htfBearBias && (m.rsi <= 46.0) &&
                    (CheckSweepPair(rates[last], rates[prev], m.pdl, atr, false, extL) ||
                     (m.asian_valid && CheckSweepPair(rates[last], rates[prev], m.asian_low, atr, false, extL)));

      bool sweepS = !htfBullBias && (m.rsi >= 54.0) &&
                    (CheckSweepPair(rates[last], rates[prev], m.pdh, atr, true, extS) ||
                     (m.asian_valid && CheckSweepPair(rates[last], rates[prev], m.asian_high, atr, true, extS)));

      if(sweepL && !sweepS)
        {
         outLong = true;
         outSweepExtreme = extL;
        }
      else if(sweepS && !sweepL)
        {
         outShort = true;
         outSweepExtreme = extS;
        }
     }

   // Engine A3: BB-in-KC Compression Squeeze Breakout
   static void EvaluateA3_SqueezeBreakout(const MqlRates &rates[], const int count,
                                          const SQuantMetrics &m,
                                          bool &outLong, bool &outShort)
     {
      outLong  = false;
      outShort = false;
      if(!m.ready || !m.bb_squeeze_recent || count < 25)
         return;

      int last = count - 1;
      double atr = MathMax(1e-6, m.atr14);
      double tr  = MathMax(rates[last].high - rates[last].low,
                   MathMax(MathAbs(rates[last].high - rates[last - 1].close),
                           MathAbs(rates[last].low  - rates[last - 1].close)));
      double rng = MathMax(1e-9, rates[last].high - rates[last].low);
      double bodyRatio = MathAbs(rates[last].close - rates[last].open) / rng;

      if(tr < 1.25 * atr || bodyRatio < 0.52 || m.vol_z < 1.15)
         return;

      bool htfNotBear = !(m.htf_close < m.htf_ema_slow && m.adx >= 28.0 && m.di_minus > m.di_plus);
      bool htfNotBull = !(m.htf_close > m.htf_ema_slow && m.adx >= 28.0 && m.di_plus > m.di_minus);

      if(rates[last].close > m.bb_upper && rates[last].close > rates[last].open &&
         m.rsi > 52.0 && m.rsi < 74.0 && htfNotBear)
         outLong = true;
      else if(rates[last].close < m.bb_lower && rates[last].close < rates[last].open &&
              m.rsi < 48.0 && m.rsi > 26.0 && htfNotBull)
         outShort = true;
     }

   static bool ComputeSLTP_v2(const string sym, const MqlRates &rates[], const int count,
                              const ENUM_SINGLE_SUBENGINE subEng, const bool isLong,
                              const double sweepExtreme, const SQuantMetrics &m, const SBinaryPreset &cfg,
                              const double minSLPrice, const double maxSLPrice, const double tp2RR,
                              double &outSL, double &outTP2, double &outSLDist)
     {
      int lookback = 10;
      if(count <= lookback)
         return false;

      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      long stopsPts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double minBrokerDist = (stopsPts + 5) * pt + (ask - bid);

      double entryPrice = isLong ? ask : bid;
      double atr14 = MathMax(m.gk_vol_price, m.atr14);

      double structDist = 0.0;
      if(subEng == SUB_A2_LIQ_SWEEP && sweepExtreme > 0.0)
        {
         structDist = isLong ? MathMax(0.0, entryPrice - sweepExtreme) + 0.50 * atr14
                             : MathMax(0.0, sweepExtreme - entryPrice) + 0.50 * atr14;
        }
      else if(subEng == SUB_A3_SQUEEZE_BO && m.bb_mid > 0.0)
        {
         structDist = isLong ? MathMax(0.0, entryPrice - m.bb_mid) + 0.65 * atr14
                             : MathMax(0.0, m.bb_mid - entryPrice) + 0.65 * atr14;
        }
      else
        {
         if(isLong)
           {
            double swLow = rates[count - 1].low;
            for(int i = count - lookback; i < count; i++)
               if(rates[i].low < swLow) swLow = rates[i].low;
            structDist = MathMax(0.0, entryPrice - swLow) + 0.50 * atr14;
           }
         else
           {
            double swHigh = rates[count - 1].high;
            for(int i = count - lookback; i < count; i++)
               if(rates[i].high > swHigh) swHigh = rates[i].high;
            structDist = MathMax(0.0, swHigh - entryPrice) + 0.50 * atr14;
           }
        }

      double volFloor = MathMax(1.6 * atr14, entryPrice * 0.0014);
      double slDist   = MathMax(MathMax(minSLPrice, MathMax(minBrokerDist, volFloor)), structDist);

      if(slDist > maxSLPrice)
         return false;

      outSLDist = slDist;
      double rrFinal = (tp2RR > 0.0) ? tp2RR : cfg.single_rr_ratio;
      double tpDist  = slDist * rrFinal;
      outSL  = NormalizeDouble(isLong ? (entryPrice - slDist) : (entryPrice + slDist), digits);
      outTP2 = NormalizeDouble(isLong ? (entryPrice + tpDist) : (entryPrice - tpDist), digits);
      return true;
     }

   static bool OpenSubOrder(CTrade &trade, const string sym, const ENUM_SINGLE_SUBENGINE subEng,
                            const bool isLong, const double lots, const double sl, const double tp)
     {
      if(lots <= 0.0)
         return false;
      string tag = "A1";
      if(subEng == SUB_A2_LIQ_SWEEP) tag = "A2";
      else if(subEng == SUB_A3_SQUEEZE_BO) tag = "A3";
      else if(subEng == SUB_A4_H1_RUNNER) tag = "A4";

      string cmt = StringFormat("QM5H_%s_%s", tag, isLong ? "L" : "S");
      bool ok = isLong ? trade.Buy(lots, sym, 0.0, sl, tp, cmt)
                       : trade.Sell(lots, sym, 0.0, sl, tp, cmt);
      if(!ok)
         PrintFormat("[ENGINE %s] OrderSend failed: ret=%u (%s) | lots=%.2f sl=%.2f tp=%.2f",
                     tag, trade.ResultRetcode(), trade.ResultRetcodeDescription(), lots, sl, tp);
      return ok;
     }

   static bool HasOpenPosition(const string sym, const ulong magic)
     {
      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         // Note: MT5 PositionClosePartial alters Comment() on hedging accounts,
         // so identify Engine A reliably as any bot position NOT belonging to Engine B.
         if(pos.Symbol() == sym && pos.Magic() == magic && StringFind(pos.Comment(), "QM5H_B_") != 0)
            return true;
        }
      return false;
     }

   static void ManageOpenPosition_v2(CTrade &trade, const string sym, const ulong magic,
                                     const MqlRates &rates[], const int count,
                                     const SQuantMetrics &m, const SBinaryPreset &cfg,
                                     const double tp1R, const double partialFrac,
                                     const int timeStopBars,
                                     double &ioInitSLDist, double &ioMaxRReached,
                                     bool &ioTp1Banked, bool &ioBeArmed, bool &ioTrailActive,
                                     datetime &ioLastModTime)
     {
      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") == 0) continue;

         bool isLong      = (pos.PositionType() == POSITION_TYPE_BUY);
         double openPrice = pos.PriceOpen();
         double curSL     = pos.StopLoss();
         double curTP     = pos.TakeProfit();
         double markPrice = isLong ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);
         int digits       = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
         double pt        = SymbolInfoDouble(sym, SYMBOL_POINT);

         if(ioInitSLDist <= 1e-6)
            ioInitSLDist = (curSL > 0.0) ? MathAbs(openPrice - curSL) : MathMax(2.0, m.atr14 * 2.0);

         double dir  = isLong ? 1.0 : -1.0;
         double curR = dir * (markPrice - openPrice) / MathMax(1e-6, ioInitSLDist);
         if(curR > ioMaxRReached)
            ioMaxRReached = curR;

         // Stagnation Time-Stop: only close stagnant setups still negative/flat after N bars
         if(timeStopBars > 0 && !ioTp1Banked && ioMaxRReached < 0.50 && curR < 0.0)
           {
            int barsHeld = Bars(sym, PERIOD_CURRENT, pos.Time(), TimeCurrent()) - 1;
            if(barsHeld >= timeStopBars)
              {
               PrintFormat("[TIME-STOP] Closing stagnant Engine A trade after %d bars (curR=%.2f, maxR=%.2f)",
                           barsHeld, curR, ioMaxRReached);
               trade.PositionClose(pos.Ticket());
               return;
              }
           }

         double newSL = curSL;

         // Phase 1: Partial TP1 Bank (default 50% at +1.0R) -> move SL to Breakeven (+0.1R)
         if(!ioTp1Banked && curR >= tp1R)
           {
            long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
            double vMin     = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
            double curVol   = pos.Volume();
            double closeLot = CRiskTargeting::NormalizeLot(sym, curVol * partialFrac);
            double remLot   = CRiskTargeting::NormalizeLot(sym, curVol - closeLot);

            if(marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING && closeLot >= vMin && remLot >= vMin)
              {
               if(trade.PositionClosePartial(pos.Ticket(), closeLot))
                 {
                  uint rc = trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)
                    {
                     ioTp1Banked = true;
                     PrintFormat("[TP1 BANKED] Closed %.2f lots at +%.2fR | Remaining=%.2f lots",
                                 closeLot, curR, remLot);
                    }
                 }
              }
            else
              {
               // Netting or 0.01 min-lot fallback: mark TP1 state and arm BE
               ioTp1Banked = true;
              }

            if(ioTp1Banked)
              {
               double beSL = NormalizeDouble(openPrice + dir * 0.10 * ioInitSLDist, digits);
               if(curSL <= 0.0 || (isLong && beSL > curSL) || (!isLong && beSL < curSL))
                  newSL = beSL;
               ioBeArmed = true;
              }
           }

         // Phase 2: ATR Structure & VWAP Runner Trailing after +1.8R
         if(curR >= 1.8 && count >= 7)
           {
            ioTrailActive = true;
            double atr = MathMax(m.gk_vol_price, m.atr14);
            double candSL = curSL;
            if(isLong)
              {
               double hi6 = rates[count - 1].high;
               for(int k = count - 6; k < count; k++)
                  if(rates[k].high > hi6) hi6 = rates[k].high;
               double chand = hi6 - 2.2 * atr;
               double vwapT = (m.vwap_bars >= 6) ? (m.vwap - 1.2 * atr) : (m.kalman_price - 1.0 * atr);
               candSL = NormalizeDouble(MathMax(chand, vwapT), digits);
               if(candSL > newSL && candSL < markPrice)
                  newSL = candSL;
              }
            else
              {
               double lo6 = rates[count - 1].low;
               for(int k = count - 6; k < count; k++)
                  if(rates[k].low < lo6) lo6 = rates[k].low;
               double chand = lo6 + 2.2 * atr;
               double vwapT = (m.vwap_bars >= 6) ? (m.vwap + 1.2 * atr) : (m.kalman_price + 1.0 * atr);
               candSL = NormalizeDouble(MathMin(chand, vwapT), digits);
               if((newSL <= 0.0 || candSL < newSL) && candSL > markPrice)
                  newSL = candSL;
              }
           }

         double atrRef   = MathMax(m.gk_vol_price, m.atr14);
         double deadband = MathMax(0.10 * atrRef, 2.0 * pt);
         long stopsPts   = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
         long freezePts  = SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
         double minDist  = MathMax(stopsPts, freezePts) * pt;

         bool improved = (newSL > 0.0) &&
                         ((isLong && (curSL <= 0.0 || newSL - curSL >= deadband) && (markPrice - newSL > minDist)) ||
                          (!isLong && (curSL <= 0.0 || curSL - newSL >= deadband) && (newSL - markPrice > minDist)));

         if(improved && (TimeCurrent() - ioLastModTime >= 10))
           {
            if(trade.PositionModify(pos.Ticket(), newSL, curTP))
               ioLastModTime = TimeCurrent();
           }
         break;
        }
     }

   // Track live MFE & optional Partial-TP1 / Breakeven for Engine A4 on real ticks
   static void ManageA4Tick(CTrade &trade, const string sym, const ulong magic,
                            const double initSLDist,
                            const double partialAtR, const double partialFrac,
                            const double beAtR, const double bePlusR, const bool beOnBarClose,
                            double &ioMaxRReached, bool &ioTp1Banked, bool &ioBeArmed,
                            datetime &ioLastModTime)
     {
      if(initSLDist <= 1e-6)
         return;
      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") == 0) continue;

         bool isLong   = (pos.PositionType() == POSITION_TYPE_BUY);
         double openPx = pos.PriceOpen();
         double curSL  = pos.StopLoss();
         double mark   = isLong ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);
         double dir    = isLong ? 1.0 : -1.0;
         double curR   = dir * (mark - openPx) / initSLDist;
         if(curR > ioMaxRReached)
            ioMaxRReached = curR;

         // Optional Partial TP1 banking (e.g. 35% at +0.75R)
         if(partialAtR > 0.0 && partialFrac > 0.0 && !ioTp1Banked && curR >= partialAtR)
           {
            long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
            double vMin     = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
            double curVol   = pos.Volume();
            double closeLot = CRiskTargeting::NormalizeLot(sym, curVol * partialFrac);
            double remLot   = CRiskTargeting::NormalizeLot(sym, curVol - closeLot);

            if(marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING && closeLot >= vMin && remLot >= vMin &&
               (curVol - closeLot) >= vMin - 1e-9)
              {
               if(trade.PositionClosePartial(pos.Ticket(), closeLot))
                 {
                  uint rc = trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)
                     ioTp1Banked = true;
                 }
              }
            else
              {
               // 0.01 min lot fallback (e.g. 1,000 USC cent account): mark partial handled & arm BE
               ioTp1Banked = true;
              }
           }

         // Breakeven arming (tick-instant when !beOnBarClose)
         if(!beOnBarClose && beAtR > 0.0 && !ioBeArmed && ioMaxRReached >= beAtR &&
            (TimeCurrent() - ioLastModTime >= 5))
           {
            int digits    = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
            double pt     = SymbolInfoDouble(sym, SYMBOL_POINT);
            long stopsPts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
            double minDist = (stopsPts + 3) * pt;
            double beSL   = NormalizeDouble(openPx + dir * bePlusR * initSLDist, digits);
            bool canMod   = isLong ? ((curSL <= 0.0 || beSL > curSL + 5.0 * pt) && (mark - beSL > minDist))
                                   : ((curSL <= 0.0 || beSL < curSL - 5.0 * pt) && (beSL - mark > minDist));
            if(canMod && trade.PositionModify(pos.Ticket(), beSL, pos.TakeProfit()))
              {
               ioBeArmed     = true;
               ioLastModTime = TimeCurrent();
              }
           }
         break;
        }
     }

   // Engine A4: H1 EMA20 Pullback + Donchian40 Breakout + H1 Close ATR Trailing Runner
   static bool EvaluateA4_H1Runner(const string sym, bool &outLong, bool &outShort,
                                   double &outSLPrice, double &outH1Atr14)
     {
      outLong     = false;
      outShort    = false;
      outSLPrice  = 0.0;
      outH1Atr14  = 0.0;

      MqlRates h1[];
      ArraySetAsSeries(h1, false);
      int n = CopyRates(sym, PERIOD_H1, 1, 350, h1);
      if(n < 260)
         return false;

      int last = n - 1;
      int prev = n - 2;
      MqlDateTime dt;
      TimeToStruct(h1[last].time, dt);
      if(dt.hour < 6 || dt.hour > 18)
         return false;

      double e20 = h1[0].close, e50 = h1[0].close, e200 = h1[0].close;
      double a20 = 2.0 / 21.0, a50 = 2.0 / 51.0, a200 = 2.0 / 201.0;
      double avgGain = 0.0, avgLoss = 0.0;
      double smTR = 0.0, smPDM = 0.0, smMDM = 0.0, adx14 = 0.0;
      double pdi = 0.0, mdi = 0.0;
      double alphaW = 1.0 / 14.0;

      for(int i = 1; i < n; i++)
        {
         double c = h1[i].close;
         e20  = a20  * c + (1.0 - a20)  * e20;
         e50  = a50  * c + (1.0 - a50)  * e50;
         e200 = a200 * c + (1.0 - a200) * e200;

         double diff = c - h1[i - 1].close;
         double gain = (diff > 0.0) ? diff : 0.0;
         double loss = (diff < 0.0) ? -diff : 0.0;
         avgGain = alphaW * gain + (1.0 - alphaW) * avgGain;
         avgLoss = alphaW * loss + (1.0 - alphaW) * avgLoss;

         double tr = MathMax(h1[i].high - h1[i].low,
                     MathMax(MathAbs(h1[i].high - h1[i - 1].close),
                             MathAbs(h1[i].low  - h1[i - 1].close)));
         double upM = h1[i].high - h1[i - 1].high;
         double dnM = h1[i - 1].low - h1[i].low;
         double pdm = (upM > dnM && upM > 0.0) ? upM : 0.0;
         double mdm = (dnM > upM && dnM > 0.0) ? dnM : 0.0;

         smTR  = alphaW * tr  + (1.0 - alphaW) * smTR;
         smPDM = alphaW * pdm + (1.0 - alphaW) * smPDM;
         smMDM = alphaW * mdm + (1.0 - alphaW) * smMDM;
         pdi = (smTR > 1e-9) ? (100.0 * smPDM / smTR) : 0.0;
         mdi = (smTR > 1e-9) ? (100.0 * smMDM / smTR) : 0.0;
         double dx = ((pdi + mdi) > 1e-9) ? (100.0 * MathAbs(pdi - mdi) / (pdi + mdi)) : 0.0;
         adx14 = alphaW * dx + (1.0 - alphaW) * adx14;
        }

      double e20Prev = h1[0].close;
      for(int i = 1; i <= prev; i++)
         e20Prev = a20 * h1[i].close + (1.0 - a20) * e20Prev;

      double rsi14 = 100.0 - 100.0 / (1.0 + avgGain / MathMax(avgLoss, 1e-9));
      double atrSum = 0.0;
      for(int i = n - 14; i < n; i++)
        {
         double tr = MathMax(h1[i].high - h1[i].low,
                     MathMax(MathAbs(h1[i].high - h1[i - 1].close),
                             MathAbs(h1[i].low  - h1[i - 1].close)));
         atrSum += tr;
        }
      double atr14 = atrSum / 14.0;
      outH1Atr14 = atr14;

      double donHi40 = h1[last - 1].high;
      double donLo40 = h1[last - 1].low;
      for(int i = last - 40; i < last; i++)
        {
         if(h1[i].high > donHi40) donHi40 = h1[i].high;
         if(h1[i].low  < donLo40) donLo40 = h1[i].low;
        }

      bool bull = (h1[last].close > e50) && (e50 > e200);
      bool bear = (h1[last].close < e50) && (e50 < e200);

      bool pullL = bull && (h1[last].low <= e20 || h1[prev].low <= e20Prev) &&
                   (h1[last].close > e20) && (h1[last].close > h1[last].open) &&
                   (rsi14 > 48.0 && rsi14 < 68.0);
      bool pullS = bear && (h1[last].high >= e20 || h1[prev].high >= e20Prev) &&
                   (h1[last].close < e20) && (h1[last].close < h1[last].open) &&
                   (rsi14 < 52.0 && rsi14 > 32.0);

      bool donL = bull && (adx14 >= 18.0) && (pdi > mdi) && (h1[last].close > donHi40);
      bool donS = bear && (adx14 >= 18.0) && (mdi > pdi) && (h1[last].close < donLo40);

      if(pullL)
        {
         double swLo = h1[last].low;
         for(int i = last - 4; i <= last; i++)
            if(h1[i].low < swLo) swLo = h1[i].low;
         outLong = true;
         outSLPrice = swLo - 0.8 * atr14;
         return true;
        }
      if(pullS)
        {
         double swHi = h1[last].high;
         for(int i = last - 4; i <= last; i++)
            if(h1[i].high > swHi) swHi = h1[i].high;
         outShort = true;
         outSLPrice = swHi + 0.8 * atr14;
         return true;
        }
      if(donL)
        {
         outLong = true;
         outSLPrice = h1[last].close - 2.0 * atr14;
         return true;
        }
      if(donS)
        {
         outShort = true;
         outSLPrice = h1[last].close + 2.0 * atr14;
         return true;
        }
      return false;
     }

   static void ManageOpenPosition_H1Runner(CTrade &trade, const string sym, const ulong magic,
                                           const double trailAtrMult, const double trailStartR,
                                           const double beAtR, const double bePlusR,
                                           const int maxHoldH1Bars,
                                           double &ioInitSLDist, double &ioMaxRReached,
                                           bool &ioBeArmed, bool &ioTrailActive)
     {
      MqlRates h1[];
      ArraySetAsSeries(h1, false);
      int n = CopyRates(sym, PERIOD_H1, 1, 20, h1);
      if(n < 16)
         return;

      double atrSum = 0.0;
      for(int i = n - 14; i < n; i++)
        {
         double tr = MathMax(h1[i].high - h1[i].low,
                     MathMax(MathAbs(h1[i].high - h1[i - 1].close),
                             MathAbs(h1[i].low  - h1[i - 1].close)));
         atrSum += tr;
        }
      double atr14 = atrSum / 14.0;
      double barClose = h1[n - 1].close;
      double barHigh  = h1[n - 1].high;
      double barLow   = h1[n - 1].low;

      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") == 0) continue;

         bool isLong = (pos.PositionType() == POSITION_TYPE_BUY);
         double dir  = isLong ? 1.0 : -1.0;
         double openPx = pos.PriceOpen();
         double curSL  = pos.StopLoss();
         if(ioInitSLDist <= 1e-6)
            ioInitSLDist = (curSL > 0.0) ? MathAbs(openPx - curSL) : (2.0 * atr14);

         int heldH1 = Bars(sym, PERIOD_H1, pos.Time(), TimeCurrent()) - 1;
         if(maxHoldH1Bars > 0 && heldH1 >= maxHoldH1Bars)
           {
            trade.PositionClose(pos.Ticket());
            return;
           }

         double favR = isLong ? ((barHigh - openPx) / MathMax(1e-6, ioInitSLDist))
                              : ((openPx - barLow)  / MathMax(1e-6, ioInitSLDist));
         if(favR > ioMaxRReached)
            ioMaxRReached = favR;

         int digits    = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
         double pt     = SymbolInfoDouble(sym, SYMBOL_POINT);
         long stopsPts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
         double minDist = (stopsPts + 3) * pt;
         double mark    = isLong ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);

         double targetSL = curSL;
         if(beAtR > 0.0 && ioMaxRReached >= beAtR)
           {
            double beSL = NormalizeDouble(openPx + dir * bePlusR * ioInitSLDist, digits);
            if(isLong ? (beSL > targetSL) : (targetSL <= 0.0 || beSL < targetSL))
              {
               targetSL  = beSL;
               ioBeArmed = true;
              }
           }

         if(ioMaxRReached >= trailStartR && atr14 > 0.0)
           {
            ioTrailActive = true;
            double trSL = isLong ? NormalizeDouble(barClose - trailAtrMult * atr14, digits)
                                 : NormalizeDouble(barClose + trailAtrMult * atr14, digits);
            if(isLong ? (trSL > targetSL) : (targetSL <= 0.0 || trSL < targetSL))
               targetSL = trSL;
           }

         bool valid = (targetSL > 0.0) &&
                      (isLong ? ((targetSL > curSL + 5.0 * pt) && (mark - targetSL > minDist))
                              : ((curSL <= 0.0 || targetSL < curSL - 5.0 * pt) && (targetSL - mark > minDist)));
         if(valid)
            trade.PositionModify(pos.Ticket(), targetSL, pos.TakeProfit());
         break;
        }
     }
  };

#endif // __QM5H_CSINGLEENGINE_MQH__

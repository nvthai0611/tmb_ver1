//+------------------------------------------------------------------+
//|                                               CRiskTargeting.mqh |
//| QM5H v2.0 - Quarter-Kelly, Equity EMA Throttle & Daily Breaker   |
//+------------------------------------------------------------------+
#ifndef __QM5H_CRISKTARGETING_MQH__
#define __QM5H_CRISKTARGETING_MQH__

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "CBinaryConfig.mqh"
#include "CQuantEstimators.mqh"

class CRiskTargeting
  {
public:
   static double NormalizeLot(const string sym, const double rawLot)
     {
      double vMin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
      double vMax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
      double vStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
      if(vStep <= 0.0) vStep = 0.01;
      if(vMin  <= 0.0) vMin  = 0.01;
      if(vMax  <= 0.0) vMax  = 100.0;

      double stepped = MathFloor((rawLot + 1e-9) / vStep) * vStep;
      double clamped = MathMax(vMin, MathMin(vMax, stepped));
      return NormalizeDouble(clamped, 2);
     }

   static double TickValuePerPriceUnit(const string sym)
     {
      double tSize = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      double tVal  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      if(tSize <= 0.0 || tVal <= 0.0)
         return 100.0;
      return tVal / tSize;
     }

   static double VolTargetingWeight(const SQuantMetrics &m, const SBinaryPreset &cfg)
     {
      if((cfg.flags & (1 << 2)) == 0)
         return 1.0;
      double annVol = MathMax(1e-4, m.ewma_vol_ann);
      double w      = cfg.target_ann_vol / annVol;
      return MathMax(0.35, MathMin(1.50, w));
     }

   // Track realized equity EMA20 and consecutive loss streak from MT5 deal history
   static void UpdateClosedTradeTelemetry(const string sym, const ulong magic,
                                          double &ioEqEma, int &ioLossStreak,
                                          datetime &ioLastDealTime)
     {
      double curEq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(ioEqEma <= 0.0)
         ioEqEma = curEq;

      datetime now = TimeCurrent();
      if(!HistorySelect(0, now))
         return;

      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != sym) continue;
         if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != magic) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;

         datetime dt = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
         if(dt <= ioLastDealTime)
            continue;

         ioLastDealTime = dt;
         double netPnL = HistoryDealGetDouble(ticket, DEAL_PROFIT) +
                         HistoryDealGetDouble(ticket, DEAL_SWAP) +
                         HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         if(netPnL < -1e-6)
            ioLossStreak++;
         else if(netPnL > 1e-6)
            ioLossStreak = 0;

         double balNow = AccountInfoDouble(ACCOUNT_BALANCE);
         double alpha  = 2.0 / 21.0;
         ioEqEma = alpha * balNow + (1.0 - alpha) * ioEqEma;
        }
     }

   static double EquityThrottleFactor(const double equityNow, const double eqEma, const int lossStreak)
     {
      if(lossStreak >= 2 || (eqEma > 0.0 && equityNow < eqEma * 0.995))
         return 0.50;
      return 1.00;
     }

   static double CalcSingleOrderLots(const string sym, const double slDistPrice,
                                     const double equity, const SQuantMetrics &m,
                                     const SBinaryPreset &cfg, const double riskCapPct,
                                     const double throttleMult)
     {
      if(slDistPrice <= 0.0 || equity <= 0.0)
         return 0.0;

      double klPenalty = (m.kl_divergence > 0.35) ? 0.50 : 1.0;
      double baseFrac  = MathMin(riskCapPct / 100.0, 0.40 * cfg.kelly_fraction);
      double wVol      = VolTargetingWeight(m, cfg);
      double effRisk   = MathMax(0.0025, MathMin(riskCapPct / 100.0, baseFrac * wVol * klPenalty * throttleMult));
      double riskUSD   = equity * effRisk;

      double usdPerLotPerDollar = TickValuePerPriceUnit(sym);
      double rawLot = riskUSD / MathMax(1e-6, slDistPrice * usdPerLotPerDollar);
      return NormalizeLot(sym, rawLot);
     }

   static double CalcDcaBaseLots(const string sym, const double devStd,
                                 const double equity, const SQuantMetrics &m,
                                 const SBinaryPreset &cfg, const double maxCutPctOverride,
                                 const int maxLayersCap, const double throttleMult,
                                 int &outEffectiveMaxLayers)
     {
      int maxK = MathMin((int)cfg.max_dca_layers, maxLayersCap);
      if(maxK < 1) maxK = 1;

      double cutPctEff = (maxCutPctOverride > 0.0) ? MathMin(cfg.hard_equity_cut_pct, maxCutPctOverride) : cfg.hard_equity_cut_pct;
      double usdPerLotPerDollar = TickValuePerPriceUnit(sym);
      double maxLossUSD = equity * (cutPctEff / 100.0);
      double wVol = MathMin(1.0, VolTargetingWeight(m, cfg)) * throttleMult;
      double vMin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
      if(vMin <= 0.0) vMin = 0.01;

      double lotMult = MathMin(cfg.dca_lot_mult, 1.30);
      double worstZ = cfg.dca_z_entry + cfg.dca_z_step * MathPow((double)(maxK - 1), 1.15);
      double atrRef = MathMax(m.gk_vol_price, m.atr14);
      double refPx  = MathMax(m.kalman_price, SymbolInfoDouble(sym, SYMBOL_BID));
      double tailDistFloor = MathMax(18.0, MathMax(3.2 * atrRef, refPx * 0.0040));
      double cutDistFromFirst = MathMax(tailDistFloor, 1.35 * worstZ * MathMax(devStd, 1.0));

      for(int kTry = maxK; kTry >= 1; kTry--)
        {
         double expDist = 0.0;
         for(int k = 0; k < kTry; k++)
           {
            double zk = (k == 0) ? cfg.dca_z_entry : (cfg.dca_z_entry + cfg.dca_z_step * MathPow((double)k, 1.15));
            double offset = MathMax(0.0, (zk - cfg.dca_z_entry) * devStd);
            double distToCut = MathMax(0.25 * devStd, cutDistFromFirst - offset);
            expDist += MathPow(lotMult, (double)k) * distToCut;
           }
         double minLossAtVMin = vMin * usdPerLotPerDollar * expDist;
         if(minLossAtVMin <= maxLossUSD || kTry == 1)
           {
            outEffectiveMaxLayers = kTry;
            double rawBase = (maxLossUSD * 0.85 * wVol) / MathMax(1e-6, usdPerLotPerDollar * expDist);
            return NormalizeLot(sym, rawBase);
           }
        }
      outEffectiveMaxLayers = 1;
      return vMin;
     }

   static bool CheckProjectedMarginOK(const string sym, const ENUM_ORDER_TYPE oType,
                                      const double lots, const double price,
                                      const double minMarginLevelPct = 500.0)
     {
      double marginReq = 0.0;
      if(!OrderCalcMargin(oType, sym, lots, price, marginReq))
         return false;
      double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
      double margin   = AccountInfoDouble(ACCOUNT_MARGIN);
      double projUsed = margin + marginReq;
      if(projUsed <= 1e-6)
         return true;
      double projLevel = (equity / projUsed) * 100.0;
      return (projLevel >= minMarginLevelPct);
     }

   static double CalcFloatingPnLByPrefix(const string sym, const ulong magic, const string prefix)
     {
      double pnl = 0.0;
      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(prefix != "" && StringFind(pos.Comment(), prefix) != 0) continue;
         pnl += pos.Profit() + pos.Swap() + pos.Commission();
        }
      return pnl;
     }

   static double CalcDrawdownPct(const double floatingPnL, const double refEquity)
     {
      if(floatingPnL >= 0.0 || refEquity <= 1e-6)
         return 0.0;
      return (-floatingPnL / refEquity) * 100.0;
     }
  };

#endif // __QM5H_CRISKTARGETING_MQH__

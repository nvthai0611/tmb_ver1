//+------------------------------------------------------------------+
//|                                                   CDcaEngine.mqh |
//| QM5H v2.0 - Anti-Knife VWAP/OU DCA + HJB Skew + Basket Time-Stop |
//+------------------------------------------------------------------+
#ifndef __QM5H_CDCAENGINE_MQH__
#define __QM5H_CDCAENGINE_MQH__

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include "CBinaryConfig.mqh"
#include "CQuantEstimators.mqh"
#include "CRiskTargeting.mqh"

struct SBasketStats
  {
   int      layers;
   int      dir;
   double   total_lots;
   double   weighted_avg_price;
   double   last_entry_price;
   double   floating_pnl;
   datetime first_open_time;
  };

class CDcaEngine
  {
public:
   static double ActiveAnchorPrice(const SQuantMetrics &m)
     {
      return (m.vwap_bars >= 12) ? m.vwap : m.kalman_price;
     }

   static double ActiveZScore(const SQuantMetrics &m)
     {
      return (m.vwap_bars >= 12) ? m.vwap_z : m.z_score;
     }

   static double CalcDeviationScale(const SQuantMetrics &m)
     {
      double atr = MathMax(1e-6, m.atr14);
      if(m.vwap_bars >= 12)
         return MathMax(0.6 * atr, m.vwap_std);
      return MathMax(0.6 * atr, m.gk_vol_price);
     }

   static double RequiredZScore(const SBinaryPreset &cfg, const int layerIndex,
                                const double zEntryOverride = 0.0, const double zStepOverride = 0.0)
     {
      double z0   = (zEntryOverride > 0.0) ? zEntryOverride : cfg.dca_z_entry;
      double step = (zStepOverride > 0.0)  ? zStepOverride  : cfg.dca_z_step;
      if(layerIndex <= 0)
         return z0;
      return z0 + step * MathPow((double)layerIndex, 1.10);
     }

   static void EvaluateSignals(const string sym, const MqlRates &rates[], const int count,
                               const SQuantMetrics &m, const SBinaryPreset &cfg,
                               const SBasketStats &basket, const int effectiveMaxLayers,
                               const double devStd, const double zEntryOverride, const double zStepOverride,
                               bool &outLong, bool &outShort)
     {
      outLong  = false;
      outShort = false;
      if(!m.ready || count < 5)
         return;
      if(basket.layers >= effectiveMaxLayers)
         return;

      int last = count - 1;
      double rng = MathMax(1e-9, rates[last].high - rates[last].low);
      double lowerWickRatio = (MathMin(rates[last].open, rates[last].close) - rates[last].low) / rng;
      double upperWickRatio = (rates[last].high - MathMax(rates[last].open, rates[last].close)) / rng;

      // Anti-falling-knife confirmation: wick rejection OR reversal bar OR RSI rebound
      bool exhaustBull = (lowerWickRatio >= 0.25) || (rates[last].close > rates[last].open) || (m.rsi > m.rsi_prev + 0.5);
      bool exhaustBear = (upperWickRatio >= 0.25) || (rates[last].close < rates[last].open) || (m.rsi < m.rsi_prev - 0.5);

      double zNow = ActiveZScore(m);
      double reqZ = RequiredZScore(cfg, basket.layers, zEntryOverride, zStepOverride);
      double ask  = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid  = SymbolInfoDouble(sym, SYMBOL_BID);

      if(basket.layers == 0)
        {
         if(zNow <= -reqZ && exhaustBull)
            outLong = true;
         else if(zNow >= reqZ && exhaustBear)
            outShort = true;
         return;
        }

      double minPriceImprove = MathMax(0.45 * devStd, 0.85 * MathMax(m.gk_vol_price, m.atr14));
      if(basket.dir == 1)
        {
         if(zNow <= -reqZ && exhaustBull && (ask <= basket.last_entry_price - minPriceImprove))
            outLong = true;
        }
      else if(basket.dir == -1)
        {
         if(zNow >= reqZ && exhaustBear && (bid >= basket.last_entry_price + minPriceImprove))
            outShort = true;
        }
     }

   static void GetBasketStats(const string sym, const ulong magic, SBasketStats &outStats)
     {
      ZeroMemory(outStats);
      double weightedSum = 0.0;
      double frictionUSD = 0.0;
      double lastTime    = 0.0;
      datetime firstTime = 0;
      CPositionInfo pos;

      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") != 0) continue;

         int pDir = (pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
         if(outStats.dir == 0)
            outStats.dir = pDir;

         double vol = pos.Volume();
         double px  = pos.PriceOpen();
         outStats.layers++;
         outStats.total_lots   += vol;
         weightedSum           += vol * px;
         outStats.floating_pnl += pos.Profit() + pos.Swap() + pos.Commission();
         frictionUSD           += MathMax(0.0, -(pos.Swap() + pos.Commission()));

         datetime ptOpen = pos.Time();
         if(firstTime == 0 || ptOpen < firstTime)
            firstTime = ptOpen;

         double openT = (double)pos.TimeMsc();
         if(openT >= lastTime)
           {
            lastTime = openT;
            outStats.last_entry_price = px;
           }
        }

      outStats.first_open_time = firstTime;
      if(outStats.layers > 0 && outStats.total_lots > 0.0)
        {
         double tickValPerDollar = CRiskTargeting::TickValuePerPriceUnit(sym);
         double frictionPriceAdj = frictionUSD / MathMax(1e-6, outStats.total_lots * tickValPerDollar);
         outStats.weighted_avg_price = (weightedSum / outStats.total_lots) + (double)outStats.dir * frictionPriceAdj;
        }
     }

   static double ComputeSkewedBasketTP(const string sym, const SBasketStats &basket,
                                       const double devStd, const SQuantMetrics &m,
                                       const SBinaryPreset &cfg, const int barsHeld = 0,
                                       const int dcaTimeStopBars = 96)
     {
      if(basket.layers <= 0 || basket.dir == 0)
         return 0.0;

      double atr = MathMax(m.gk_vol_price, m.atr14);
      double baseTpDist = MathMax(1.00 * devStd, 0.90 * atr);
      double gammaEff   = MathMax(cfg.dca_skew_gamma, 0.22);
      double skewFactor = ((cfg.flags & (1 << 4)) != 0) ? MathExp(-gammaEff * (double)(basket.layers - 1)) : 1.0;

      // Time-decay exit squeeze: after half of max hold bars, smoothly tighten TP toward breakeven + buffer
      int decayStart = (dcaTimeStopBars > 0) ? MathMax(16, dcaTimeStopBars / 2) : 48;
      int decaySpan  = MathMax(12, decayStart);
      double timeDecay  = (barsHeld > decayStart) ? MathMax(0.15, 1.0 - (double)(barsHeld - decayStart) / (double)decaySpan) : 1.0;
      double minFloor   = MathMax(0.12 * atr, SymbolInfoDouble(sym, SYMBOL_ASK) - SymbolInfoDouble(sym, SYMBOL_BID) + 0.60);
      double targetDist = MathMax(minFloor, baseTpDist * skewFactor * timeDecay);

      double skewTP = basket.weighted_avg_price + (double)basket.dir * targetDist;
      double anchor = ActiveAnchorPrice(m);

      // Anchor cap toward central VWAP when VWAP lies comfortably ahead
      if(basket.dir == 1 && anchor > basket.weighted_avg_price + 0.50 * atr)
         skewTP = MathMin(skewTP, anchor);
      else if(basket.dir == -1 && anchor < basket.weighted_avg_price - 0.50 * atr)
         skewTP = MathMax(skewTP, anchor);

      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      return NormalizeDouble(skewTP, digits);
     }

   static bool OpenLayer(CTrade &trade, const string sym, const bool isLong,
                         const int layerIndex, const double baseLots,
                         const SBinaryPreset &cfg)
     {
      double lotMult = MathMin(cfg.dca_lot_mult, 1.30);
      double rawLot  = baseLots * MathPow(lotMult, (double)layerIndex);
      double lots    = CRiskTargeting::NormalizeLot(sym, rawLot);
      if(lots <= 0.0)
         return false;

      string cmt = StringFormat("QM5H_B_%s%d", isLong ? "L" : "S", layerIndex);
      bool ok = isLong ? trade.Buy(lots, sym, 0.0, 0.0, 0.0, cmt)
                       : trade.Sell(lots, sym, 0.0, 0.0, 0.0, cmt);
      if(!ok)
         PrintFormat("[ENGINE B] OrderSend failed: ret=%u (%s) | layer=%d lots=%.2f",
                     trade.ResultRetcode(), trade.ResultRetcodeDescription(), layerIndex, lots);
      return ok;
     }

   static void SyncBasketTP(CTrade &trade, const string sym, const ulong magic,
                            const double targetTP, datetime &ioLastSync)
     {
      if(targetTP <= 0.0 || (TimeCurrent() - ioLastSync < 10))
         return;

      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
      long stopsPts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (stopsPts + 3) * pt;
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);

      CPositionInfo pos;
      bool modified = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") != 0) continue;

         bool isLong = (pos.PositionType() == POSITION_TYPE_BUY);
         double refPx = isLong ? bid : ask;
         if(isLong && (targetTP - refPx <= minDist)) continue;
         if(!isLong && (refPx - targetTP <= minDist)) continue;

         if(MathAbs(pos.TakeProfit() - targetTP) > 5.0 * pt)
           {
            if(trade.PositionModify(pos.Ticket(), pos.StopLoss(), NormalizeDouble(targetTP, digits)))
               modified = true;
           }
        }
      if(modified)
         ioLastSync = TimeCurrent();
     }

   static bool CloseBasketAtomic(CTrade &trade, const string sym, const ulong magic)
     {
      bool allClosed = true;
      CPositionInfo pos;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i)) continue;
         if(pos.Symbol() != sym || pos.Magic() != magic) continue;
         if(StringFind(pos.Comment(), "QM5H_B_") != 0) continue;
         if(!trade.PositionClose(pos.Ticket()))
            allClosed = false;
        }
      return allClosed;
     }
  };

#endif // __QM5H_CDCAENGINE_MQH__

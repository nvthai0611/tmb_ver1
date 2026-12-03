//+------------------------------------------------------------------+
//|                                                CGateRegister.mqh |
//|   QM5H v2.0 - 64-Bit Bitmask Gate, Ensemble Regime & Micro Guard |
//+------------------------------------------------------------------+
#ifndef __QM5H_CGATEREGISTER_MQH__
#define __QM5H_CGATEREGISTER_MQH__

#include "CBinaryConfig.mqh"
#include "CQuantEstimators.mqh"

#define BIT_GATE_DATA_READY        (((ulong)1) << 0)
#define BIT_GATE_SESSION_ACTIVE    (((ulong)1) << 1)
#define BIT_GATE_SPREAD_OK         (((ulong)1) << 2)
#define BIT_GATE_VOL_NORMAL        (((ulong)1) << 3)
#define BIT_GATE_MARGIN_OK         (((ulong)1) << 4)
#define BIT_GATE_DD_OK             (((ulong)1) << 5)
#define BIT_GATE_COOLDOWN_OK       (((ulong)1) << 6)
#define BIT_GATE_NEWS_CLEAR        (((ulong)1) << 7)
#define BIT_REGIME_TREND           (((ulong)1) << 8)
#define BIT_REGIME_MR              (((ulong)1) << 9)
#define BIT_REGIME_HTF_BULL        (((ulong)1) << 10)
#define BIT_REGIME_HTF_BEAR        (((ulong)1) << 11)
#define BIT_SIG_SINGLE_LONG        (((ulong)1) << 12)
#define BIT_SIG_SINGLE_SHORT       (((ulong)1) << 13)
#define BIT_OU_HALFLIFE_VALID      (((ulong)1) << 14)
#define BIT_SIG_DCA_LONG           (((ulong)1) << 15)
#define BIT_SIG_DCA_SHORT          (((ulong)1) << 16)
#define BIT_ARB_ENGINE_A_ACTIVE    (((ulong)1) << 17)
#define BIT_ARB_ENGINE_B_ACTIVE    (((ulong)1) << 18)
#define BIT_ARB_RECOVERY_FREEZE    (((ulong)1) << 19)

#define BIT_EXEC_BE_ARMED          (((ulong)1) << 32)
#define BIT_EXEC_TRAIL_ACTIVE      (((ulong)1) << 33)
#define BIT_EXEC_BASKET_SKEW_ON    (((ulong)1) << 34)
#define BIT_EXEC_KILL_SWITCH       (((ulong)1) << 35)
#define BIT_EXEC_TP1_BANKED        (((ulong)1) << 36)
#define BIT_EXEC_THROTTLED         (((ulong)1) << 37)
#define BIT_EXEC_DAILY_LOCKED      (((ulong)1) << 38)

#define MASK_LAYER_COUNT           ((ulong)0x0000000000F00000)
#define MASK_QUANT_CONF            ((ulong)0x00000000FF000000)

class CGateRegister
  {
private:
   ulong m_reg;
   bool  m_vol_tripped;
   int   m_vol_clear_streak;

   void SetBit(const ulong mask, const bool on)
     {
      if(on) m_reg |= mask;
      else   m_reg &= ~mask;
     }

   bool CheckSessionUTC7(const uchar startHour, const uchar endHour) const
     {
      datetime utc7 = TimeGMT() + 7 * 3600;
      MqlDateTime dt;
      TimeToStruct(utc7, dt);
      int mins = dt.hour * 60 + dt.min;

      // Hard rollover blackout: 03:45 - 05:15 UTC+7
      if(mins >= (3 * 60 + 45) && mins <= (5 * 60 + 15))
         return false;

      if(startHour <= endHour)
         return (dt.hour >= (int)startHour && dt.hour < (int)endHour);
      return (dt.hour >= (int)startHour || dt.hour < (int)endHour);
     }

   bool CheckEconomicCalendarClear(const string sym) const
     {
      if((bool)MQLInfoInteger(MQL_TESTER))
         return true;

      datetime now = TimeTradeServer();
      MqlCalendarValue values[];
      ResetLastError();
      int total = CalendarValueHistory(values, now - 1800, now + 1800);
      if(total <= 0)
         return true;

      string base  = StringSubstr(sym, 0, 3);
      string quote = StringSubstr(sym, 3, 3);
      for(int i = 0; i < total; i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id, ev))
            continue;
         if(ev.importance != CALENDAR_IMPORTANCE_HIGH)
            continue;
         MqlCalendarCountry cty;
         if(!CalendarCountryById(ev.country_id, cty))
            continue;
         if(cty.currency == "USD" || cty.currency == base || cty.currency == quote)
            return false;
        }
      return true;
     }

public:
   CGateRegister(void)
     {
      m_reg              = (ulong)0;
      m_vol_tripped      = false;
      m_vol_clear_streak = 0;
     }

   ulong Value(void) const { return m_reg; }
   uint  Low32(void) const { return (uint)(m_reg & (ulong)0xFFFFFFFF); }
   bool  HasBit(const ulong mask) const { return ((m_reg & mask) == mask); }

   void SetLayerCount(const int layers)
     {
      ulong clipped = (ulong)MathMax(0, MathMin(15, layers));
      m_reg = (m_reg & ~MASK_LAYER_COUNT) | (clipped << 20);
     }

   void SetConfidenceScore(const double entropy, const double klDiv)
     {
      double raw = 255.0 * MathMax(0.0, 1.0 - entropy / MathLog(2.0)) * MathExp(-0.5 * klDiv);
      ulong q = (ulong)MathMax(0, MathMin(255, (int)MathFloor(raw)));
      m_reg = (m_reg & ~MASK_QUANT_CONF) | (q << 24);
     }

   void SetArbiterFlags(const bool engineA, const bool engineB, const bool freeze)
     {
      SetBit(BIT_ARB_ENGINE_A_ACTIVE, engineA);
      SetBit(BIT_ARB_ENGINE_B_ACTIVE, engineB);
      SetBit(BIT_ARB_RECOVERY_FREEZE, freeze);
     }

   void SetExecFlags(const bool beArmed, const bool trailActive, const bool skewOn,
                     const bool killTripped, const bool tp1Banked,
                     const bool throttled, const bool dailyLocked)
     {
      SetBit(BIT_EXEC_BE_ARMED, beArmed);
      SetBit(BIT_EXEC_TRAIL_ACTIVE, trailActive);
      SetBit(BIT_EXEC_BASKET_SKEW_ON, skewOn);
      SetBit(BIT_EXEC_KILL_SWITCH, killTripped);
      SetBit(BIT_EXEC_TP1_BANKED, tp1Banked);
      SetBit(BIT_EXEC_THROTTLED, throttled);
      SetBit(BIT_EXEC_DAILY_LOCKED, dailyLocked);
     }

   void UpdateAll(const SQuantMetrics &m, const SBinaryPreset &cfg,
                  const string sym, const bool marginOk, const bool ddOk, const bool cooldownOk,
                  const bool dailyOk, const bool useSessionFilter, const bool useNewsFilter,
                  const double maxSpreadPriceOverride,
                  const bool singleLongSig, const bool singleShortSig,
                  const bool dcaLongSig, const bool dcaShortSig)
     {
      SetBit(BIT_GATE_DATA_READY, m.ready);

      bool sessOk = (!useSessionFilter) || CheckSessionUTC7(cfg.session_start_hour, cfg.session_end_hour);
      SetBit(BIT_GATE_SESSION_ACTIVE, sessOk);

      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double spPrice = (double)SymbolInfoInteger(sym, SYMBOL_SPREAD) * pt;
      double binScale = (digits == 3 || digits == 5) ? 10.0 : 1.0;
      double maxSpPrice = (maxSpreadPriceOverride > 0.0)
                          ? maxSpreadPriceOverride
                          : (cfg.max_spread_points * binScale * pt);
      bool spOk = (spPrice <= maxSpPrice) && (spPrice <= MathMax(maxSpPrice, 0.22 * m.atr_slow));
      SetBit(BIT_GATE_SPREAD_OK, spOk);

      bool tripNow = (m.vol_shock_ratio > 2.8) || (m.bns_jump_ratio > 0.42) ||
                     (m.cusum_pos > 5.5) || (m.ewma_vol_ann > 3.5 * cfg.target_ann_vol);
      if(tripNow)
        {
         m_vol_tripped      = true;
         m_vol_clear_streak = 0;
        }
      else if(m_vol_tripped)
        {
         if(m.vol_shock_ratio < 1.9 && m.bns_jump_ratio < 0.30 && m.cusum_pos < 3.2)
           {
            m_vol_clear_streak++;
            if(m_vol_clear_streak >= 2)
               m_vol_tripped = false;
           }
         else
            m_vol_clear_streak = 0;
        }
      SetBit(BIT_GATE_VOL_NORMAL, !m_vol_tripped);

      SetBit(BIT_GATE_MARGIN_OK, marginOk);
      SetBit(BIT_GATE_DD_OK, ddOk && dailyOk);
      SetBit(BIT_GATE_COOLDOWN_OK, cooldownOk);
      bool newsOk = (!useNewsFilter) || CheckEconomicCalendarClear(sym);
      SetBit(BIT_GATE_NEWS_CLEAR, newsOk);

      // v2.0 Relaxed Ensemble Regime Classification (balanced Single vs DCA activation)
      bool trendReg = m.ready && (m.regime_score >= 0.15 || (m.er21 >= 0.30 && m.chop14 <= 48.0)) && (m.adx >= 18.0);
      bool mrReg    = m.ready &&
                      (m.er21 <= 0.36) && (m.adx <= 28.0) &&
                      (m.chop14 >= 46.0 || m.regime_score <= 0.10) &&
                      (MathAbs(m.vwap_slope_norm) <= 0.55);
      SetBit(BIT_REGIME_TREND, trendReg);
      SetBit(BIT_REGIME_MR, mrReg);

      bool htfBull = m.ready && (m.htf_close > m.htf_ema_fast) && (m.htf_ema_fast > m.htf_ema_slow) &&
                     (m.htf_ema_fast >= m.htf_ema_fast_prev);
      bool htfBear = m.ready && (m.htf_close < m.htf_ema_fast) && (m.htf_ema_fast < m.htf_ema_slow) &&
                     (m.htf_ema_fast <= m.htf_ema_fast_prev);
      SetBit(BIT_REGIME_HTF_BULL, htfBull);
      SetBit(BIT_REGIME_HTF_BEAR, htfBear);

      SetBit(BIT_SIG_SINGLE_LONG, singleLongSig);
      SetBit(BIT_SIG_SINGLE_SHORT, singleShortSig);

      bool ouValid = m.ready && (m.ou_df_tstat < -1.40) &&
                     (m.ou_halflife >= 2.0) &&
                     (m.ou_halflife <= MathMax(72.0, cfg.ou_halflife_max_bars));
      SetBit(BIT_OU_HALFLIFE_VALID, ouValid);

      SetBit(BIT_SIG_DCA_LONG, dcaLongSig);
      SetBit(BIT_SIG_DCA_SHORT, dcaShortSig);

      SetConfidenceScore(m.shannon_entropy, m.kl_divergence);
     }

   string GateSummaryString(void) const
     {
      return StringFormat("D:%d S:%d Sp:%d V:%d M:%d DD:%d CD:%d N:%d | Tr:%d MR:%d OU:%d HB:%d HS:%d",
                          HasBit(BIT_GATE_DATA_READY) ? 1 : 0,
                          HasBit(BIT_GATE_SESSION_ACTIVE) ? 1 : 0,
                          HasBit(BIT_GATE_SPREAD_OK) ? 1 : 0,
                          HasBit(BIT_GATE_VOL_NORMAL) ? 1 : 0,
                          HasBit(BIT_GATE_MARGIN_OK) ? 1 : 0,
                          HasBit(BIT_GATE_DD_OK) ? 1 : 0,
                          HasBit(BIT_GATE_COOLDOWN_OK) ? 1 : 0,
                          HasBit(BIT_GATE_NEWS_CLEAR) ? 1 : 0,
                          HasBit(BIT_REGIME_TREND) ? 1 : 0,
                          HasBit(BIT_REGIME_MR) ? 1 : 0,
                          HasBit(BIT_OU_HALFLIFE_VALID) ? 1 : 0,
                          HasBit(BIT_REGIME_HTF_BULL) ? 1 : 0,
                          HasBit(BIT_REGIME_HTF_BEAR) ? 1 : 0);
     }
  };

#endif // __QM5H_CGATEREGISTER_MQH__

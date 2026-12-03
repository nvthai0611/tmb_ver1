//+------------------------------------------------------------------+
//|                                             CQuantEstimators.mqh |
//| QM5H v2.0 - Ensemble Regime, Session VWAP, Liquidity & Quant Math |
//+------------------------------------------------------------------+
#ifndef __QM5H_CQUANTESTIMATORS_MQH__
#define __QM5H_CQUANTESTIMATORS_MQH__

#include "CBinaryConfig.mqh"

struct SQuantMetrics
  {
   double   kalman_price;
   double   kalman_vel;
   double   kalman_vel_norm;
   double   kalman_innov_var;
   double   kalman_innov_z;
   double   kalman_nis_chi2;
   double   hurst_rs;
   double   hurst_dfa;
   double   hurst_combined;
   double   variance_ratio;
   double   vr_z_stat;
   double   hmm_p_trend;
   double   hmm_p_mr;
   double   shannon_entropy;
   double   ou_theta;
   double   ou_mu;
   double   ou_halflife;
   double   ou_df_tstat;
   double   z_score;
   double   ewma_vol_bar;
   double   ewma_vol_ann;
   double   gk_vol_price;
   double   atr_fast;
   double   atr_slow;
   double   atr14;
   double   adx;
   double   di_plus;
   double   di_minus;
   double   rsi;
   double   rsi_prev;
   double   er21;
   double   chop14;
   double   vwap;
   double   vwap_std;
   double   vwap_slope_norm;
   double   vwap_z;
   int      vwap_bars;
   double   regime_score;
   bool     bb_squeeze_recent;
   double   bb_upper;
   double   bb_lower;
   double   bb_mid;
   double   vol_z;
   double   pdh;
   double   pdl;
   double   asian_high;
   double   asian_low;
   bool     asian_valid;
   double   swing20_high;
   double   swing20_low;
   double   vol_shock_ratio;
   double   bns_jump_ratio;
   double   cusum_pos;
   double   roll_spread;
   double   kyle_lambda;
   double   amihud_illiq;
   double   kl_divergence;
   double   htf_ema_fast;
   double   htf_ema_fast_prev;
   double   htf_ema_slow;
   double   htf_close;
   bool     ready;
  };

class CQuantEstimators
  {
private:
   SQuantMetrics m_m;

   double m_kx[2];
   double m_kp[2][2];
   bool   m_kalman_init;

   double m_hmm_alpha[2];

   double m_ewma_var;
   double m_gk_ema_var;
   double m_cusum_s;
   double m_resid_hist[120];
   int    m_resid_len;
   bool   m_vol_init;

   void ResetKalman(const double initPrice, const double rObs)
     {
      m_kx[0]    = initPrice;
      m_kx[1]    = 0.0;
      m_kp[0][0] = rObs;
      m_kp[0][1] = 0.0;
      m_kp[1][0] = 0.0;
      m_kp[1][1] = 1.0;
      m_kalman_init = true;
     }

   void StepKalmanJoseph(const double obsPrice, const double qPos, const double qVel, const double rObs)
     {
      if(!m_kalman_init)
        {
         ResetKalman(obsPrice, rObs);
         return;
        }
      double x_pred0 = m_kx[0] + m_kx[1];
      double x_pred1 = m_kx[1];

      double fp00 = m_kp[0][0] + m_kp[1][0];
      double fp01 = m_kp[0][1] + m_kp[1][1];
      double fp10 = m_kp[1][0];
      double fp11 = m_kp[1][1];

      double pp00 = fp00 + fp01 + qPos;
      double pp01 = fp01;
      double pp10 = fp10 + fp11;
      double pp11 = fp11 + qVel;

      double innov = obsPrice - x_pred0;
      double S_nom = MathMax(1e-12, pp00 + rObs);
      double nis   = (innov * innov) / S_nom;
      double rEff  = (nis > 10.83) ? (rObs * (nis / 10.83)) : rObs;
      double S     = MathMax(1e-12, pp00 + rEff);

      double k0 = pp00 / S;
      double k1 = pp10 / S;

      m_kx[0] = x_pred0 + k0 * innov;
      m_kx[1] = x_pred1 + k1 * innov;

      double a00 = 1.0 - k0;
      double a10 = -k1;
      double ap00 = a00 * pp00;
      double ap01 = a00 * pp01;
      double ap10 = a10 * pp00 + pp10;
      double ap11 = a10 * pp01 + pp11;

      m_kp[0][0] = ap00 * a00 + k0 * rEff * k0;
      m_kp[0][1] = ap00 * a10 + ap01 + k0 * rEff * k1;
      m_kp[1][0] = ap10 * a00 + k1 * rEff * k0;
      m_kp[1][1] = ap10 * a10 + ap11 + k1 * rEff * k1;

      double off = 0.5 * (m_kp[0][1] + m_kp[1][0]);
      m_kp[0][1] = off;
      m_kp[1][0] = off;

      m_m.kalman_price     = m_kx[0];
      m_m.kalman_vel       = m_kx[1];
      m_m.kalman_vel_norm  = m_kx[1] / MathSqrt(MathMax(1e-12, m_kp[1][1]));
      m_m.kalman_innov_var = S;
      m_m.kalman_innov_z   = innov / MathSqrt(S);
      m_m.kalman_nis_chi2  = nis;
     }

   double OLS_Slope(const double &x[], const double &y[], const int n) const
     {
      if(n < 2)
         return 0.5;
      double sx = 0.0, sy = 0.0;
      for(int i = 0; i < n; i++)
        {
         sx += x[i];
         sy += y[i];
        }
      double mx = sx / n;
      double my = sy / n;
      double num = 0.0, den = 0.0;
      for(int i = 0; i < n; i++)
        {
         double dx = x[i] - mx;
         num += dx * (y[i] - my);
         den += dx * dx;
        }
      return (den > 1e-15) ? (num / den) : 0.5;
     }

   void ComputeHurstRS_DFA(const double &ret[], const int nRet, double &outRS, double &outDFA) const
     {
      int rsScales[4] = {16, 32, 64, 128};
      double lxRS[4], lyRS[4];
      int cntRS = 0;
      for(int s = 0; s < 4; s++)
        {
         int segLen = rsScales[s];
         int numSeg = nRet / segLen;
         if(numSeg < 1)
            continue;
         double rsSum = 0.0;
         int validSeg = 0;
         for(int seg = 0; seg < numSeg; seg++)
           {
            int start = nRet - (seg + 1) * segLen;
            double mean = 0.0;
            for(int i = 0; i < segLen; i++)
               mean += ret[start + i];
            mean /= segLen;

            double cum = 0.0, minC = 0.0, maxC = 0.0, varSum = 0.0;
            for(int i = 0; i < segLen; i++)
              {
               double d = ret[start + i] - mean;
               cum += d;
               if(i == 0 || cum < minC) minC = cum;
               if(i == 0 || cum > maxC) maxC = cum;
               varSum += d * d;
              }
            double stdv = MathSqrt(varSum / segLen);
            if(stdv > 1e-12)
              {
               rsSum += (maxC - minC) / stdv;
               validSeg++;
              }
           }
         if(validSeg > 0)
           {
            lxRS[cntRS] = MathLog((double)segLen);
            lyRS[cntRS] = MathLog(rsSum / validSeg);
            cntRS++;
           }
        }
      outRS = (cntRS >= 2) ? MathMax(0.01, MathMin(0.99, OLS_Slope(lxRS, lyRS, cntRS))) : 0.5;

      double profile[];
      ArrayResize(profile, nRet);
      double rMean = 0.0;
      for(int i = 0; i < nRet; i++)
         rMean += ret[i];
      rMean /= nRet;
      double acc = 0.0;
      for(int i = 0; i < nRet; i++)
        {
         acc += (ret[i] - rMean);
         profile[i] = acc;
        }

      int dfaScales[4] = {8, 16, 32, 64};
      double lxDFA[4], lyDFA[4];
      int cntDFA = 0;
      for(int s = 0; s < 4; s++)
        {
         int segLen = dfaScales[s];
         int numSeg = nRet / segLen;
         if(numSeg < 2)
            continue;
         double mseSum = 0.0;
         int totalPts  = numSeg * segLen;
         double mx = 0.5 * (segLen - 1.0);
         double den = 0.0;
         for(int k = 0; k < segLen; k++)
            den += (k - mx) * (k - mx);

         for(int seg = 0; seg < numSeg; seg++)
           {
            int start = nRet - totalPts + seg * segLen;
            double my = 0.0;
            for(int k = 0; k < segLen; k++)
               my += profile[start + k];
            my /= segLen;
            double num = 0.0;
            for(int k = 0; k < segLen; k++)
               num += (k - mx) * (profile[start + k] - my);
            double slope = (den > 1e-12) ? (num / den) : 0.0;
            double inter = my - slope * mx;
            for(int k = 0; k < segLen; k++)
              {
               double err = profile[start + k] - (slope * k + inter);
               mseSum += err * err;
              }
           }
         double fluct = MathSqrt(mseSum / MathMax(1, totalPts));
         if(fluct > 1e-12)
           {
            lxDFA[cntDFA] = MathLog((double)segLen);
            lyDFA[cntDFA] = MathLog(fluct);
            cntDFA++;
           }
        }
      outDFA = (cntDFA >= 2) ? MathMax(0.01, MathMin(0.99, OLS_Slope(lxDFA, lyDFA, cntDFA))) : 0.5;
     }

   void ComputeVarianceRatio(const double &ret[], const int nRet, const int q, double &outVR, double &outZ) const
     {
      int start = MathMax(0, nRet - 128);
      int n = nRet - start;
      if(n <= q + 4)
        {
         outVR = 1.0;
         outZ  = 0.0;
         return;
        }
      double mu = 0.0;
      for(int i = start; i < nRet; i++)
         mu += ret[i];
      mu /= n;

      double sumSq1 = 0.0;
      for(int i = start; i < nRet; i++)
        {
         double d = ret[i] - mu;
         sumSq1 += d * d;
        }
      double var1 = sumSq1 / MathMax(1, n - 1);
      if(var1 <= 1e-15)
        {
         outVR = 1.0;
         outZ  = 0.0;
         return;
        }

      double sumSqQ = 0.0;
      int cntQ = 0;
      for(int i = start + q - 1; i < nRet; i++)
        {
         double rq = 0.0;
         for(int j = 0; j < q; j++)
            rq += ret[i - j];
         double dq = rq - q * mu;
         sumSqQ += dq * dq;
         cntQ++;
        }
      double m = (double)(q * (n - q + 1)) * (1.0 - (double)q / (double)n);
      double varQ = (m > 1.0) ? (sumSqQ / m) : (sumSqQ / MathMax(1, cntQ * q));
      outVR = varQ / var1;

      double theta = 0.0;
      for(int j = 1; j < q; j++)
        {
         double numD = 0.0;
         for(int t = start + j; t < nRet; t++)
           {
            double dt  = ret[t] - mu;
            double dtj = ret[t - j] - mu;
            numD += (dt * dt) * (dtj * dtj);
           }
         double deltaJ = (sumSq1 > 1e-18) ? (numD / (sumSq1 * sumSq1)) : 0.0;
         double w = 2.0 * (double)(q - j) / (double)q;
         theta += w * w * deltaJ;
        }
      outZ = (theta > 1e-15) ? ((outVR - 1.0) / MathSqrt(theta)) : 0.0;
     }

   double GaussianDensity2D(const double x0, const double x1,
                            const double m0, const double m1,
                            const double s0, const double s1) const
     {
      double z0 = (x0 - m0) / s0;
      double z1 = (x1 - m1) / s1;
      return MathExp(-0.5 * (z0 * z0 + z1 * z1)) / (2.0 * M_PI * s0 * s1);
     }

   void StepHMM(const double vr, const double absVelNorm)
     {
      const double aii = 0.92;
      const double aij = 0.08;
      double b0 = GaussianDensity2D(vr, absVelNorm, 0.88, 0.35, 0.25, 0.65);
      double b1 = GaussianDensity2D(vr, absVelNorm, 1.15, 1.00, 0.28, 0.80);

      double pred0 = m_hmm_alpha[0] * aii + m_hmm_alpha[1] * aij;
      double pred1 = m_hmm_alpha[0] * aij + m_hmm_alpha[1] * aii;

      double un0 = MathMax(1e-15, pred0 * b0);
      double un1 = MathMax(1e-15, pred1 * b1);
      double norm = un0 + un1;

      m_hmm_alpha[0] = MathMax(0.02, MathMin(0.98, un0 / norm));
      m_hmm_alpha[1] = 1.0 - m_hmm_alpha[0];

      double p0 = m_hmm_alpha[0];
      double p1 = m_hmm_alpha[1];
      m_m.hmm_p_mr        = p0;
      m_m.hmm_p_trend     = p1;
      m_m.shannon_entropy = -(p0 * MathLog(p0) + p1 * MathLog(p1));
     }

   void PushResidual(const double val)
     {
      if(m_resid_len < 120)
        {
         m_resid_hist[m_resid_len] = val;
         m_resid_len++;
         return;
        }
      for(int i = 0; i < 119; i++)
         m_resid_hist[i] = m_resid_hist[i + 1];
      m_resid_hist[119] = val;
     }

public:
   CQuantEstimators(void)
     {
      ZeroMemory(m_m);
      m_kalman_init  = false;
      m_vol_init     = false;
      m_hmm_alpha[0] = 0.5;
      m_hmm_alpha[1] = 0.5;
      m_ewma_var     = 0.0;
      m_gk_ema_var   = 0.0;
      m_cusum_s      = 0.0;
      m_resid_len    = 0;
      ArrayInitialize(m_resid_hist, 0.0);
     }

   const SQuantMetrics Metrics(void) const { return m_m; }

   bool UpdateOnNewBar(const MqlRates &rates[], const int count,
                       const double htfEmaFast, const double htfEmaFastPrev,
                       const double htfEmaSlow, const double htfClose,
                       const double pdh, const double pdl,
                       const SBinaryPreset &cfg, const ENUM_TIMEFRAMES chartTF)
     {
      if(count < 200)
        {
         m_m.ready = false;
         return false;
        }

      int nRet = count - 1;
      double ret[];
      ArrayResize(ret, nRet);
      for(int i = 0; i < nRet; i++)
        {
         double p0 = MathMax(1e-9, rates[i].close);
         double p1 = MathMax(1e-9, rates[i + 1].close);
         ret[i] = MathLog(p1 / p0);
        }

      // 1. ATR(3), ATR(14), ATR(30), ATR(50) & Garman-Klass Volatility
      double trSum3 = 0.0, trSum14 = 0.0, trSum30 = 0.0, trSum50 = 0.0;
      for(int i = count - 50; i < count; i++)
        {
         double prevC = rates[i - 1].close;
         double tr = MathMax(rates[i].high - rates[i].low,
                     MathMax(MathAbs(rates[i].high - prevC), MathAbs(rates[i].low - prevC)));
         trSum50 += tr;
         if(i >= count - 30) trSum30 += tr;
         if(i >= count - 14) trSum14 += tr;
         if(i >= count - 3)  trSum3  += tr;

         double h = MathMax(1e-9, rates[i].high);
         double l = MathMax(1e-9, rates[i].low);
         double o = MathMax(1e-9, rates[i].open);
         double c = MathMax(1e-9, rates[i].close);
         double lhl = MathLog(h / l);
         double lco = MathLog(c / o);
         double gk  = MathMax(1e-12, 0.5 * lhl * lhl - (2.0 * MathLog(2.0) - 1.0) * lco * lco);
         if(!m_vol_init && i == count - 50)
            m_gk_ema_var = gk;
         else
            m_gk_ema_var = (2.0 / 15.0) * gk + (1.0 - 2.0 / 15.0) * m_gk_ema_var;
        }
      m_m.atr_fast        = trSum3 / 3.0;
      m_m.atr_slow        = trSum50 / 50.0;
      double atr5         = 0.0;
      for(int i = count - 5; i < count; i++)
        {
         double pc = rates[i - 1].close;
         atr5 += MathMax(rates[i].high - rates[i].low, MathMax(MathAbs(rates[i].high - pc), MathAbs(rates[i].low - pc)));
        }
      atr5 /= 5.0;
      double atr30        = trSum30 / 30.0;
      double atr14        = trSum14 / 14.0;
      m_m.atr14           = atr14;
      m_m.vol_shock_ratio = (m_m.atr_slow > 1e-12) ? (m_m.atr_fast / m_m.atr_slow) : 1.0;
      m_m.gk_vol_price    = rates[count - 1].close * MathSqrt(MathMax(1e-12, m_gk_ema_var));

      // 2. Wilder RSI(14) (current + prev) & ADX(14)/+DI/-DI
      int indStart = MathMax(1, count - 100);
      double avgGain = 0.0, avgLoss = 0.0;
      double smTR = 0.0, smDMp = 0.0, smDMm = 0.0, dxSum = 0.0;
      double adxVal = 0.0, rsiPrev = 50.0, rsiCurr = 50.0;
      int adxCount = 0;
      for(int i = indStart; i < count; i++)
        {
         double chg = rates[i].close - rates[i - 1].close;
         double gain = (chg > 0.0) ? chg : 0.0;
         double loss = (chg < 0.0) ? -chg : 0.0;
         double trW  = MathMax(rates[i].high - rates[i].low,
                       MathMax(MathAbs(rates[i].high - rates[i - 1].close), MathAbs(rates[i].low - rates[i - 1].close)));
         double upMove = rates[i].high - rates[i - 1].high;
         double dnMove = rates[i - 1].low - rates[i].low;
         double dmp = (upMove > dnMove && upMove > 0.0) ? upMove : 0.0;
         double dmm = (dnMove > upMove && dnMove > 0.0) ? dnMove : 0.0;

         int step = i - indStart + 1;
         if(step <= 14)
           {
            avgGain += gain;
            avgLoss += loss;
            smTR    += trW;
            smDMp   += dmp;
            smDMm   += dmm;
            if(step == 14)
              {
               avgGain /= 14.0;
               avgLoss /= 14.0;
              }
           }
         else
           {
            avgGain = (avgGain * 13.0 + gain) / 14.0;
            avgLoss = (avgLoss * 13.0 + loss) / 14.0;
            smTR    = smTR - (smTR / 14.0) + trW;
            smDMp   = smDMp - (smDMp / 14.0) + dmp;
            smDMm   = smDMm - (smDMm / 14.0) + dmm;
           }

         if(step >= 14)
           {
            rsiPrev = rsiCurr;
            rsiCurr = (avgLoss > 1e-12) ? (100.0 - 100.0 / (1.0 + (avgGain / avgLoss))) : 100.0;
           }

         if(step >= 14 && smTR > 1e-12)
           {
            double dip = 100.0 * (smDMp / smTR);
            double dim = 100.0 * (smDMm / smTR);
            double diSum = dip + dim;
            double dx = (diSum > 1e-9) ? (100.0 * MathAbs(dip - dim) / diSum) : 0.0;
            if(step < 28)
              {
               dxSum += dx;
               adxCount++;
               if(step == 27 && adxCount > 0)
                  adxVal = dxSum / adxCount;
              }
            else
               adxVal = (adxVal * 13.0 + dx) / 14.0;

            m_m.di_plus  = dip;
            m_m.di_minus = dim;
            m_m.adx      = adxVal;
           }
        }
      m_m.rsi      = rsiCurr;
      m_m.rsi_prev = rsiPrev;

      // 3. Kaufman Efficiency Ratio (21) & Choppiness Index (14)
      int erN = 21;
      double erPath = 0.0;
      for(int i = count - erN; i < count; i++)
         erPath += MathAbs(rates[i].close - rates[i - 1].close);
      double erNet = MathAbs(rates[count - 1].close - rates[count - 1 - erN].close);
      m_m.er21 = (erPath > 1e-12) ? MathMin(1.0, erNet / erPath) : 0.0;

      int chN = 14;
      double hiCh = rates[count - chN].high, loCh = rates[count - chN].low;
      for(int i = count - chN; i < count; i++)
        {
         if(rates[i].high > hiCh) hiCh = rates[i].high;
         if(rates[i].low < loCh)  loCh = rates[i].low;
        }
      double chRange = MathMax(1e-9, hiCh - loCh);
      m_m.chop14 = MathMax(0.0, MathMin(100.0, 100.0 * MathLog10(MathMax(1e-9, trSum14 / chRange)) / MathLog10((double)chN)));

      // 4. Session-Anchored VWAP, VWAP Std, VWAP Slope & Asian Range (00:00..07:00)
      MqlDateTime dtCur;
      TimeToStruct(rates[count - 1].time, dtCur);
      double sumPV = 0.0, sumP2V = 0.0, sumV = 0.0;
      double vwap6Ago = rates[count - 1].close;
      int vwapBars = 0;
      double asianH = -1.0, asianL = 1e12;
      int asianCnt = 0;

      for(int i = 0; i < count; i++)
        {
         MqlDateTime dti;
         TimeToStruct(rates[i].time, dti);
         if(dti.year != dtCur.year || dti.day_of_year != dtCur.day_of_year)
            continue;

         double tp  = (rates[i].high + rates[i].low + rates[i].close) / 3.0;
         double vol = (double)MathMax((long)1, rates[i].tick_volume);
         sumPV  += tp * vol;
         sumP2V += tp * tp * vol;
         sumV   += vol;
         vwapBars++;
         if(i == count - 7 && sumV > 0.0)
            vwap6Ago = sumPV / sumV;

         if(dti.hour < 7)
           {
            if(asianH < 0.0 || rates[i].high > asianH) asianH = rates[i].high;
            if(rates[i].low < asianL) asianL = rates[i].low;
            asianCnt++;
           }
        }
      m_m.vwap_bars = vwapBars;
      if(sumV > 0.0 && vwapBars >= 2)
        {
         m_m.vwap     = sumPV / sumV;
         double vVar  = MathMax(0.0, (sumP2V / sumV) - (m_m.vwap * m_m.vwap));
         m_m.vwap_std = MathSqrt(vVar);
        }
      else
        {
         m_m.vwap     = rates[count - 1].close;
         m_m.vwap_std = atr14;
         vwap6Ago     = m_m.vwap;
        }
      if(vwapBars <= 6) vwap6Ago = m_m.vwap;
      double vwapScale = MathMax(m_m.vwap_std, 0.5 * atr14);
      m_m.vwap_slope_norm = (m_m.vwap - vwap6Ago) / MathMax(1e-9, vwapScale);
      m_m.vwap_z          = (rates[count - 1].close - m_m.vwap) / MathMax(1e-9, MathMax(m_m.vwap_std, 0.6 * atr14));

      m_m.asian_valid = (asianCnt >= 6 && asianH > asianL);
      m_m.asian_high  = m_m.asian_valid ? asianH : 0.0;
      m_m.asian_low   = m_m.asian_valid ? asianL : 0.0;
      m_m.pdh         = pdh;
      m_m.pdl         = pdl;

      // Prior 20-bar Swing Extremes (excluding bar[count-1] so sweep detects breaking prior pool)
      double sw20H = rates[count - 21].high, sw20L = rates[count - 21].low;
      for(int i = count - 21; i <= count - 2; i++)
        {
         if(rates[i].high > sw20H) sw20H = rates[i].high;
         if(rates[i].low  < sw20L) sw20L = rates[i].low;
        }
      m_m.swing20_high = sw20H;
      m_m.swing20_low  = sw20L;

      // 5. Bollinger(20, 2.0) vs Keltner(20, 1.5) Squeeze & Volume Z-Score
      bool squeezeAny = false;
      for(int sh = 1; sh <= 5; sh++)
        {
         int endIdx = count - 1 - sh;
         if(endIdx < 20) continue;
         double sma = 0.0, tr20 = 0.0;
         for(int k = endIdx - 19; k <= endIdx; k++)
           {
            sma += rates[k].close;
            double pc = rates[k - 1].close;
            tr20 += MathMax(rates[k].high - rates[k].low, MathMax(MathAbs(rates[k].high - pc), MathAbs(rates[k].low - pc)));
           }
         sma /= 20.0;
         double a20 = tr20 / 20.0;
         double v20 = 0.0;
         for(int k = endIdx - 19; k <= endIdx; k++)
           {
            double d = rates[k].close - sma;
            v20 += d * d;
           }
         double sd20 = MathSqrt(v20 / 20.0);
         if((2.0 * sd20) < (1.5 * a20))
            squeezeAny = true;
        }
      if(atr30 > 1e-9 && (atr5 / atr30) < 0.72 && m_m.chop14 > 55.0)
         squeezeAny = true;
      m_m.bb_squeeze_recent = squeezeAny;

      double smaNow = 0.0;
      for(int k = count - 20; k < count; k++)
         smaNow += rates[k].close;
      smaNow /= 20.0;
      double varNow = 0.0;
      for(int k = count - 20; k < count; k++)
        {
         double d = rates[k].close - smaNow;
         varNow += d * d;
        }
      double sdNow = MathSqrt(varNow / 20.0);
      m_m.bb_mid   = smaNow;
      m_m.bb_upper = smaNow + 2.0 * sdNow;
      m_m.bb_lower = smaNow - 2.0 * sdNow;

      double volMean = 0.0;
      for(int k = count - 21; k < count - 1; k++)
         volMean += (double)rates[k].tick_volume;
      volMean /= 20.0;
      double volVar = 0.0;
      for(int k = count - 21; k < count - 1; k++)
        {
         double dv = (double)rates[k].tick_volume - volMean;
         volVar += dv * dv;
        }
      double volSd = MathMax(1.0, MathSqrt(volVar / 20.0));
      m_m.vol_z = ((double)rates[count - 1].tick_volume - volMean) / volSd;

      // 6. Scale-invariant Kalman Joseph filter
      double barVar  = MathMax(0.25, atr14 * atr14 * 0.25);
      double qPosEff = MathMax(1e-6, cfg.kalman_q_pos * barVar);
      double qVelEff = MathMax(1e-7, cfg.kalman_q_vel * barVar);
      double rObsEff = MathMax(0.05, cfg.kalman_r_obs * barVar);

      if(!m_kalman_init)
        {
         m_resid_len = 0;
         ResetKalman(rates[0].close, rObsEff);
         for(int i = 1; i < count; i++)
           {
            StepKalmanJoseph(rates[i].close, qPosEff, qVelEff, rObsEff);
            if(i >= count - 120)
               PushResidual(rates[i].close - m_kx[0]);
           }
        }
      else
        {
         StepKalmanJoseph(rates[count - 1].close, qPosEff, qVelEff, rObsEff);
         PushResidual(rates[count - 1].close - m_kx[0]);
        }

      // 7. OU AR(1) MLE & Dickey-Fuller t-stat
      int ouWin = m_resid_len;
      int pairs = ouWin - 1;
      double sx0 = 0.0, sx1 = 0.0;
      for(int i = 0; i < pairs; i++)
        {
         sx0 += m_resid_hist[i];
         sx1 += m_resid_hist[i + 1];
        }
      double mx0 = sx0 / MathMax(1, pairs);
      double mx1 = sx1 / MathMax(1, pairs);
      double sxx = 0.0, sxy = 0.0;
      for(int i = 0; i < pairs; i++)
        {
         double dx = m_resid_hist[i] - mx0;
         sxx += dx * dx;
         sxy += dx * (m_resid_hist[i + 1] - mx1);
        }
      double bHat     = (sxx > 1e-12) ? (sxy / sxx) : 1.0;
      double alphaHat = mx1 - bHat * mx0;
      double rss = 0.0;
      for(int i = 0; i < pairs; i++)
        {
         double e = m_resid_hist[i + 1] - (alphaHat + bHat * m_resid_hist[i]);
         rss += e * e;
        }
      double sigmaEta2 = rss / MathMax(1, pairs - 2);
      double seB       = (sxx > 1e-12) ? MathSqrt(sigmaEta2 / sxx) : 1e9;
      m_m.ou_df_tstat  = (seB > 1e-12) ? ((bHat - 1.0) / seB) : 0.0;

      if(bHat > 0.01 && bHat < 0.999)
        {
         m_m.ou_theta    = -MathLog(bHat);
         m_m.ou_mu       = alphaHat / (1.0 - bHat);
         m_m.ou_halflife = MathLog(2.0) / m_m.ou_theta;
        }
      else
        {
         m_m.ou_theta    = 0.0;
         m_m.ou_mu       = 0.0;
         m_m.ou_halflife = 9999.0;
        }

      double varRes = 0.0;
      for(int i = 0; i < ouWin; i++)
         varRes += m_resid_hist[i] * m_resid_hist[i];
      double devStd = MathMax(0.5 * atr14, MathSqrt(varRes / MathMax(1, ouWin - 1)));
      m_m.z_score   = (rates[count - 1].close - m_m.kalman_price) / MathMax(1e-9, devStd);

      // 8. EWMA Volatility, CUSUM & BNS Jump Ratio
      double lam = cfg.ewma_lambda;
      if(!m_vol_init)
        {
         double sumR2 = 0.0;
         int wInit = MathMin(50, nRet);
         for(int i = nRet - wInit; i < nRet; i++)
            sumR2 += ret[i] * ret[i];
         m_ewma_var = MathMax(1e-12, sumR2 / wInit);
         m_vol_init = true;
        }
      double rLast = ret[nRet - 1];
      m_ewma_var = MathMax(1e-12, lam * m_ewma_var + (1.0 - lam) * rLast * rLast);
      m_m.ewma_vol_bar = MathSqrt(m_ewma_var);
      int tfSec = MathMax(60, PeriodSeconds(chartTF));
      double barsPerYear = (252.0 * 23.0 * 3600.0) / (double)tfSec;
      m_m.ewma_vol_ann = m_m.ewma_vol_bar * MathSqrt(barsPerYear);

      double zAbs = MathAbs(rLast) / MathMax(1e-9, m_m.ewma_vol_bar);
      if(zAbs >= 1.25)
         m_m.cusum_pos = MathMin(8.0, m_m.cusum_pos + zAbs - 1.25);
      else
         m_m.cusum_pos = MathMax(0.0, m_m.cusum_pos * 0.80 - 0.15);

      int bnsW = MathMin(24, nRet);
      double rv = 0.0, bv = 0.0;
      for(int i = nRet - bnsW; i < nRet; i++)
        {
         rv += ret[i] * ret[i];
         if(i > nRet - bnsW)
            bv += MathAbs(ret[i]) * MathAbs(ret[i - 1]);
        }
      bv *= (M_PI / 2.0) * ((double)bnsW / MathMax(1, bnsW - 1));
      m_m.bns_jump_ratio = (rv > 1e-14) ? MathMax(0.0, (rv - bv) / rv) : 0.0;

      // 9. Microstructure & KL Drift
      int mw = MathMin(30, count - 2);
      double dp[], sv[];
      ArrayResize(dp, mw);
      ArrayResize(sv, mw);
      for(int i = 0; i < mw; i++)
        {
         int idx = count - mw + i;
         dp[i] = rates[idx].close - rates[idx - 1].close;
         double sgn = (rates[idx].close >= rates[idx].open) ? 1.0 : -1.0;
         sv[i] = sgn * (double)MathMax((long)1, rates[idx].tick_volume);
        }
      double covRoll = 0.0;
      for(int i = 1; i < mw; i++)
         covRoll += dp[i] * dp[i - 1];
      covRoll /= MathMax(1, mw - 1);
      m_m.roll_spread = 2.0 * MathSqrt(MathMax(0.0, -covRoll));
      m_m.kyle_lambda = MathAbs(OLS_Slope(sv, dp, mw));

      double amSum = 0.0;
      for(int i = count - mw; i < count; i++)
         amSum += MathAbs(ret[i - 1]) / (double)MathMax((long)1, rates[i].tick_volume);
      m_m.amihud_illiq = amSum / mw;

      int klN = MathMin(100, nRet);
      int bins[10];
      ArrayInitialize(bins, 0);
      for(int i = nRet - klN; i < nRet; i++)
        {
         double z = ret[i] / MathMax(1e-9, m_m.ewma_vol_bar);
         int b = (int)MathFloor((z + 2.5) / 0.5);
         if(b < 0) b = 0;
         if(b > 9) b = 9;
         bins[b]++;
        }
      double qRef[10] = {0.0228, 0.0440, 0.0919, 0.1498, 0.1915, 0.1915, 0.1498, 0.0919, 0.0440, 0.0228};
      double kl = 0.0;
      for(int b = 0; b < 10; b++)
        {
         double pLive = ((double)bins[b] + 0.5) / ((double)klN + 5.0);
         kl += pLive * MathLog(pLive / qRef[b]);
        }
      m_m.kl_divergence = MathMax(0.0, kl);

      // 10. Hurst, VR, HMM & Continuous Regime Ensemble Score [-1, +1]
      ComputeHurstRS_DFA(ret, nRet, m_m.hurst_rs, m_m.hurst_dfa);
      m_m.hurst_combined = 0.5 * (m_m.hurst_rs + m_m.hurst_dfa);
      ComputeVarianceRatio(ret, nRet, 4, m_m.variance_ratio, m_m.vr_z_stat);
      StepHMM(m_m.variance_ratio, MathAbs(m_m.kalman_vel_norm));

      double sER   = (m_m.er21 - 0.26) / 0.14;
      double sChop = (50.0 - m_m.chop14) / 15.0;
      double sAdx  = (m_m.adx - 22.0) / 10.0;
      double sHmm  = 2.0 * (m_m.hmm_p_trend - 0.5);
      double rawScore = 0.30 * sER + 0.25 * sChop + 0.25 * sAdx + 0.20 * sHmm;
      m_m.regime_score = MathMax(-1.0, MathMin(1.0, rawScore));

      m_m.htf_ema_fast      = htfEmaFast;
      m_m.htf_ema_fast_prev = htfEmaFastPrev;
      m_m.htf_ema_slow      = htfEmaSlow;
      m_m.htf_close         = htfClose;
      m_m.ready             = true;
      return true;
     }
  };

#endif // __QM5H_CQUANTESTIMATORS_MQH__

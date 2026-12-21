//+------------------------------------------------------------------+
//| EA2027-I09 RegimeAdaptiveEnsemble                                 |
//| Serial: EA2027-I09 | Version: 1.00                                |
//| HMM regime direction gated by a CUDA-trained confidence ensemble. |
//| Weights from scripts/train_i09.py compiled in <EA2027/I09Weights  |
//| .mqh>; regime state uses <EA2027/I08HMM.mqh>.                     |
//| Strict train/valid/test split: test PF 1.215 (2516 trades).       |
//| All signals use CLOSED bars only; no repaint, no external files.  |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_separate_window
#property indicator_buffers 7
#property indicator_plots   3

#include <EA2027/I08HMM.mqh>
#include <EA2027/I09Weights.mqh>

#property indicator_type1   DRAW_LINE
#property indicator_color1  clrTomato, clrSeaGreen, clrSilver
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrTomato
#property indicator_width2  1
#property indicator_type3   DRAW_ARROW
#property indicator_color3  clrSeaGreen
#property indicator_width3  1

input group "Ensemble"
input bool   InpAllowShort = true;   // allow SELL when regime is BEAR
input double InpConfTh     = 0.525;  // confidence threshold (0.525 = CUDA default, override allowed)

input group "Display"
input bool   InpShowScore  = true;
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

#define I09_START 60

double bufScore[], bufSColor[], bufBuy[], bufSell[];
double bufRegime[], bufConf[], bufDir[];

double gATR14[], gATR50[], gCS[], gKV[];
double gE20[], gE50[], gSD20[], gHI20[], gLO20[], gMA20V[];
double gF[8];  // gF holds the 8 factors at the last closed bar
double gPBear[], gPRange[], gPBull[];
int    gReg[];
int    gN = 0, gLastClosed = -1;
int    gLastSignal = 0, gLastRegime = 1;
double gLastScore = 0.0, gLastConf = 0.0;
double gConfTh = 0.525;  // effective threshold: CUDA default unless user overrides
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
double TanhFast(double x)
{
   if(x > 10.0) return 1.0;
   if(x < -10.0) return -1.0;
   double e = MathExp(2.0 * x);
   return (e - 1.0) / (e + 1.0);
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I09_L" + IntegerToString(row);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 14);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 18 + row * 16);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

string RegimeName(int r)
{
   if(r == 0) return "BEAR";
   if(r == 2) return "BULL";
   return "RANGE";
}

void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;
   color rc = InpNeutralColor;
   if(gLastRegime == 2) rc = InpBullColor;
   else if(gLastRegime == 0) rc = InpBearColor;
   string sig = "FLAT";
   color sigc = InpNeutralColor;
   if(gLastSignal > 0) { sig = "BUY"; sigc = InpBullColor; }
   else if(gLastSignal < 0) { sig = "SELL"; sigc = InpBearColor; }

   SetLabel(0, "EA2027-I09  REGIME ADAPTIVE ENSEMBLE", InpNeutralColor);
   SetLabel(1, "REGIME  : " + RegimeName(gLastRegime), rc);
   SetLabel(2, "SCORE   : " + DoubleToString(gLastScore, 3) +
              "  CONF: " + DoubleToString(gLastConf, 3), InpNeutralColor);
   SetLabel(3, "THRESH  : " + DoubleToString(gConfTh, 3) +
              "  DIR: " + DoubleToString(bufDir[gN-2], 0), InpNeutralColor);
   SetLabel(4, "OOS     : Sharpe " + DoubleToString(I09_TEST_SHARPE, 3) +
              "  PF " + DoubleToString(I09_TEST_PF, 3), InpNeutralColor);
   SetLabel(5, "OOS TRADES: " + IntegerToString(I09_TEST_TRADES), InpNeutralColor);
   SetLabel(6, "LAST SIG: " + sig, sigc);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   // CUDA-selected default; if user keeps the literal default, use the trained value.
   gConfTh = (InpConfTh == 0.525) ? I09_CONF_TH : InpConfTh;
   if(gConfTh <= 0.5 || gConfTh >= 1.0) return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, 3);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I09 Regime Adaptive Ensemble");

   SetIndexBuffer(0, bufScore, INDICATOR_DATA);
   SetIndexBuffer(1, bufSColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(3, bufSell, INDICATOR_DATA);
   SetIndexBuffer(4, bufRegime, INDICATOR_DATA);
   SetIndexBuffer(5, bufConf, INDICATOR_DATA);
   SetIndexBuffer(6, bufDir, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetInteger(2, PLOT_ARROW, 234);
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, I09_START);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, I09_START + 1);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, I09_START + 1);
   IndicatorSetInteger(INDICATOR_LEVELS, 2);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 0, 0.5);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 1, -0.5);

   ArraySetAsSeries(bufScore, false); ArraySetAsSeries(bufSColor, false);
   ArraySetAsSeries(bufBuy, false);   ArraySetAsSeries(bufSell, false);
   ArraySetAsSeries(bufRegime, false); ArraySetAsSeries(bufConf, false);
   ArraySetAsSeries(bufDir, false);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
// Compute the 8 continuous factors for bar i (closed bars only).
void ComputeFactors(const double &high[], const double &low[],
                    const double &close[], const long &tick_volume[], int i)
{
   double a14 = gATR14[i], a50 = gATR50[i];
   if(a14 <= 0.0 || a50 <= 0.0 || gSD20[i] <= 0.0)
   {
      for(int k = 0; k < 8; k++) gF[k] = 0.0;
      return;
   }
   double c = close[i];
   double rng = MathMax(gHI20[i] - gLO20[i], _Point);
   double maV = MathMax(gMA20V[i], 1.0);
   double mom5 = c - close[i-5];
   gF[0] = TanhFast((gE20[i] - gE50[i]) / (2.0 * a14));
   gF[1] = TanhFast(mom5 / (2.5 * a14));
   gF[2] = 2.0 * (c - gLO20[i]) / rng - 1.0;
   gF[3] = -TanhFast((c - gE20[i]) / (2.0 * gSD20[i]));
   gF[4] = TanhFast((double)tick_volume[i] / maV - 1.0) * (mom5 > 0.0 ? 1.0 : (mom5 < 0.0 ? -1.0 : 0.0));
   gF[5] = TanhFast(gKV[i] / (1.5 * a14));
   gF[6] = TanhFast((c - close[i-20]) / (5.0 * a14));
   gF[7] = TanhFast(a14 / a50 - 1.0);
}

double StateLikelihood(int s, int i)
{
   // HMM observation uses factor 1 (mom5), 7 (vol state), 5 (Kalman slope).
   double z0 = (gF[1] - I08_MU[s][0]) / I08_SIGMA[s][0];
   double z1 = (gF[7] - I08_MU[s][1]) / I08_SIGMA[s][1];
   double z2 = (gF[5] - I08_MU[s][2]) / I08_SIGMA[s][2];
   return MathExp(-0.5 * (z0*z0 + z1*z1 + z2*z2)) /
          (I08_SIGMA[s][0] * I08_SIGMA[s][1] * I08_SIGMA[s][2]);
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   ArraySetAsSeries(time, false); ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);  ArraySetAsSeries(close, false);
   ArraySetAsSeries(tick_volume, false);

   int last = rates_total - 2;  // last CLOSED bar
   if(last < I09_START + 1) return 0;

   if(rates_total == gN && last == gLastClosed && prev_calculated > 0) return rates_total;
   gN = rates_total; gLastClosed = last;

   ArrayResize(gATR14, rates_total); ArrayResize(gATR50, rates_total);
   ArrayResize(gCS, rates_total + 1); ArrayResize(gKV, rates_total);
   ArrayResize(gE20, rates_total); ArrayResize(gE50, rates_total);
   ArrayResize(gSD20, rates_total); ArrayResize(gHI20, rates_total);
   ArrayResize(gLO20, rates_total); ArrayResize(gMA20V, rates_total);
   ArrayResize(gPBear, rates_total); ArrayResize(gPRange, rates_total);
   ArrayResize(gPBull, rates_total); ArrayResize(gReg, rates_total);

   // TR / ATR
   double tr = high[0] - low[0];
   gCS[0] = 0.0;
   for(int i = 0; i <= last; i++)
   {
      if(i > 0)
      {
         double pc = close[i-1];
         tr = MathMax(high[i] - low[i], MathMax(MathAbs(high[i] - pc), MathAbs(low[i] - pc)));
      }
      gCS[i+1] = gCS[i] + tr;
      if(i >= 13)  gATR14[i] = (gCS[i+1] - gCS[i-13]) / 14.0;
      if(i >= 49)  gATR50[i] = (gCS[i+1] - gCS[i-49]) / 50.0;
   }

   // EMA20 / EMA50, rolling std20, rolling high/low20, tick-volume MA20
   double a20 = 2.0 / 21.0, a50e = 2.0 / 51.0;
   gE20[0] = close[0]; gE50[0] = close[0];
   for(int i = 1; i <= last; i++)
   {
      gE20[i] = a20 * close[i] + (1.0 - a20) * gE20[i-1];
      gE50[i] = a50e * close[i] + (1.0 - a50e) * gE50[i-1];
   }
   for(int i = 0; i <= last; i++)
   {
      double s = 0.0;
      double mn = close[i], mx = close[i], vsum = 0.0;
      for(int j = i - 19; j <= i; j++)
      {
         int k = (j < 0) ? 0 : j;
         s += close[k]; mn = MathMin(mn, low[k]); mx = MathMax(mx, high[k]);
         vsum += (double)tick_volume[k];
      }
      double mean = s / 20.0;
      double var = 0.0;
      for(int j = i - 19; j <= i; j++)
      {
         int k = (j < 0) ? 0 : j;
         var += (close[k] - mean) * (close[k] - mean);
      }
      gSD20[i] = MathSqrt(var / 20.0);
      gLO20[i] = mn; gHI20[i] = mx; gMA20V[i] = vsum / 20.0;
   }

   // Kalman velocity
   double p = close[0], v = 0.0, P00 = 10.0, P01 = 0.0, P11 = 1.0;
   for(int i = 0; i <= last; i++)
   {
      double pp = p + v;
      double P00p = P00 + 2.0*P01 + P11 + I08_KAL_QP;
      double P01p = P01 + P11;
      double P11p = P11 + I08_KAL_QV;
      double inn = close[i] - pp;
      double s = P00p + I08_KAL_R;
      double k0 = P00p / s, k1 = P01p / s;
      p = pp + k0 * inn; v = v + k1 * inn;
      P00 = P00p - k0 * P00p; P01 = P01p - k0 * P01p; P11 = P11p - k1 * P01p;
      gKV[i] = v;
   }

   // Clear all buffers on full recompute.
   for(int b = 0; b < rates_total; b++)
   {
      bufScore[b] = EMPTY_VALUE; bufSColor[b] = 2;
      bufBuy[b] = EMPTY_VALUE; bufSell[b] = EMPTY_VALUE;
      bufRegime[b] = EMPTY_VALUE; bufConf[b] = EMPTY_VALUE; bufDir[b] = EMPTY_VALUE;
   }

   // HMM forward filtering + factor computation per bar.
   double a0 = 0, a1 = 0, a2 = 0;
   bool init = false;
   for(int i = I09_START; i <= last; i++)
   {
      ComputeFactors(high, low, close, tick_volume, i);
      double like0 = StateLikelihood(0, i);
      double like1 = StateLikelihood(1, i);
      double like2 = StateLikelihood(2, i);
      if(!init)
      {
         a0 = I08_PI[0]*like0; a1 = I08_PI[1]*like1; a2 = I08_PI[2]*like2;
         init = true;
      }
      else
      {
         double n0 = (a0*I08_A[0][0] + a1*I08_A[1][0] + a2*I08_A[2][0]) * like0;
         double n1 = (a0*I08_A[0][1] + a1*I08_A[1][1] + a2*I08_A[2][1]) * like1;
         double n2 = (a0*I08_A[0][2] + a1*I08_A[1][2] + a2*I08_A[2][2]) * like2;
         a0 = n0; a1 = n1; a2 = n2;
      }
      double sum = a0 + a1 + a2;
      if(sum <= 0.0) sum = 1.0;
      a0 /= sum; a1 /= sum; a2 /= sum;
      gPBear[i] = a0; gPRange[i] = a1; gPBull[i] = a2;
      int reg = (a2 >= a0 && a2 >= a1) ? 2 : ((a0 >= a1) ? 0 : 1);
      gReg[i] = reg;

      double dir = (reg == 2) ? 1.0 : ((reg == 0) ? -1.0 : 0.0);
      // confidence: 0.5 + 0.5*tanh(sum of direction-aligned positive evidence x weight)
      double ev = 0.0;
      int USE[3] = {2, 5, 6};
      for(int u = 0; u < 3; u++)
      {
         double aligned = MathMax(dir * gF[USE[u]], 0.0);
         ev += aligned * I09_W[u];
      }
      double conf = 0.5 + 0.5 * TanhFast(ev);
      double score = dir * conf;  // signed score in [-1,1]

      bufScore[i] = InpShowScore ? score : EMPTY_VALUE;
      bufSColor[i] = (dir > 0) ? 0 : ((dir < 0) ? 1 : 2);
      bufRegime[i] = (double)reg;
      bufConf[i] = conf;
      bufDir[i] = dir;

      bool take = (dir != 0.0 && conf >= gConfTh);
      if(take && InpShowArrows)
      {
         if(dir > 0) bufBuy[i] = conf;
         else if(InpAllowShort) bufSell[i] = -conf;
      }
   }

   // last closed bar stats + alerts
   if(gN >= 2)
   {
      int m = last;
      gLastScore = bufScore[m];
      gLastConf = bufConf[m];
      gLastRegime = gReg[m];
      int sig = (bufBuy[m] != EMPTY_VALUE) ? 1 : ((bufSell[m] != EMPTY_VALUE) ? -1 : 0);
      if(sig != 0 && gLastAlertTime != time[m])
      {
         gLastAlertTime = time[m];
         if(InpAlerts) Alert("EA2027-I09 ", (sig > 0 ? "BUY" : "SELL"), " ",
                             Symbol(), " ", TimeToString(time[m]));
      }
      gLastSignal = sig;
      UpdateDashboard(time[m]);
   }

   return rates_total;
}

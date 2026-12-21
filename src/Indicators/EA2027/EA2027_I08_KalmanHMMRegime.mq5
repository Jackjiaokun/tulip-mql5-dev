//+------------------------------------------------------------------+
//| EA2027-I08 KalmanHMMRegime                                        |
//| Serial: EA2027-I08 | Version: 1.00                                |
//| Kalman filter (state-space) + Gaussian HMM regime detection.      |
//| HMM parameters trained on RTX 2080 Ti by scripts/train_i08.py     |
//| and compiled in from <EA2027/I08HMM.mqh>.                         |
//| All signals use CLOSED bars only; no repaint, no external files.  |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 8
#property indicator_plots   3

#include <EA2027/I08HMM.mqh>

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

input group "HMM regime"
input double InpMinProb   = 0.55;  // minimum state probability for a signal
input double InpRatio     = 1.30;  // winning state must exceed the loser by this factor
input bool   InpAllowShort= true;  // allow SELL signals in bear regime

input group "Display"
input bool   InpShowKalman = true;
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

#define I08_START 60

double bufKalman[], bufKColor[], bufBuy[], bufSell[];
double bufPBear[], bufPRange[], bufPBull[], bufSlope[];

double gTR[], gCS[], gATR14[], gATR50[], gKP[], gKV[];
double gMom[], gVol[], gSlope[], gPB[], gPR[], gPU[];
int    gState[];
int    gN = 0;
int    gLastClosed = -1;
int    gLastSignal = 0;
double gLastPUp = 0.0, gLastPDn = 0.0, gLastPR = 0.0;
double gLastSlope = 0.0, gLastKalman = 0.0;
int    gLastState = 1;
datetime gDashBar = 0;
datetime gLastAlertTime = 0;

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
   string name = "EA2027_I08_L" + IntegerToString(row);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 14);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 18 + row * 16);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

//+------------------------------------------------------------------+
string StateName(int s)
{
   if(s == 0) return "BEAR";
   if(s == 2) return "BULL";
   return "RANGE";
}

//+------------------------------------------------------------------+
void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;

   color sc = InpNeutralColor;
   if(gLastState == 2) sc = InpBullColor;
   else if(gLastState == 0) sc = InpBearColor;

   string sig = "NONE";
   color sigc = InpNeutralColor;
   if(gLastSignal > 0) { sig = "BUY"; sigc = InpBullColor; }
   else if(gLastSignal < 0) { sig = "SELL"; sigc = InpBearColor; }

   SetLabel(0, "EA2027-I08  KALMAN HMM REGIME", InpNeutralColor);
   SetLabel(1, "REGIME  : " + StateName(gLastState), sc);
   SetLabel(2, "P_BULL  : " + DoubleToString(gLastPUp, 2) +
              "  P_RANGE: " + DoubleToString(gLastPR, 2) +
              "  P_BEAR: " + DoubleToString(gLastPDn, 2), InpNeutralColor);
   SetLabel(3, "KALMAN  : " + DoubleToString(gLastKalman, 2) +
              "  SLOPE: " + DoubleToString(gLastSlope, 2), InpNeutralColor);
   SetLabel(4, "PERSIST : " + DoubleToString(I08_A[gLastState][gLastState], 3) +
              "  MINPROB: " + DoubleToString(InpMinProb, 2), InpNeutralColor);
   SetLabel(5, "MODEL   : 3-state Gaussian HMM (CUDA)", InpNeutralColor);
   SetLabel(6, "LAST SIG: " + sig, sigc);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpMinProb <= 0.5 || InpMinProb >= 1.0 || InpRatio <= 1.0)
      return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I08 Kalman HMM Regime");

   SetIndexBuffer(0, bufKalman, INDICATOR_DATA);
   SetIndexBuffer(1, bufKColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(3, bufSell, INDICATOR_DATA);
   SetIndexBuffer(4, bufPBear, INDICATOR_DATA);
   SetIndexBuffer(5, bufPRange, INDICATOR_DATA);
   SetIndexBuffer(6, bufPBull, INDICATOR_DATA);
   SetIndexBuffer(7, bufSlope, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetInteger(2, PLOT_ARROW, 234);
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, I08_START);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, I08_START + 1);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, I08_START + 1);

   ArraySetAsSeries(bufKalman, false);
   ArraySetAsSeries(bufKColor, false);
   ArraySetAsSeries(bufBuy, false);
   ArraySetAsSeries(bufSell, false);
   ArraySetAsSeries(bufPBear, false);
   ArraySetAsSeries(bufPRange, false);
   ArraySetAsSeries(bufPBull, false);
   ArraySetAsSeries(bufSlope, false);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
// Compute TR, ATR, Kalman state and the 3 HMM observation features.
void ComputeFeatures(const double &high[], const double &low[], const double &close[], int last)
{
   gTR[0] = high[0] - low[0];
   for(int i = 1; i <= last; i++)
   {
      double pc = close[i-1];
      double a = MathAbs(high[i] - pc);
      double b = MathAbs(low[i] - pc);
      gTR[i] = MathMax(high[i] - low[i], MathMax(a, b));
   }
   gCS[0] = 0.0;
   for(int i = 0; i <= last; i++) gCS[i+1] = gCS[i] + gTR[i];

   for(int i = 0; i <= last; i++)
   {
      if(i >= 13) gATR14[i] = (gCS[i+1] - gCS[i-13]) / 14.0;
      if(i >= 49) gATR50[i] = (gCS[i+1] - gCS[i-49]) / 50.0;
   }

   double p = close[0], v = 0.0;
   double P00 = 10.0, P01 = 0.0, P11 = 1.0;
   for(int i = 0; i <= last; i++)
   {
      double pp = p + v;
      double P00p = P00 + 2.0*P01 + P11 + I08_KAL_QP;
      double P01p = P01 + P11;
      double P11p = P11 + I08_KAL_QV;
      double inn = close[i] - pp;
      double s = P00p + I08_KAL_R;
      double k0 = P00p / s;
      double k1 = P01p / s;
      p = pp + k0 * inn;
      v = v + k1 * inn;
      P00 = P00p - k0 * P00p;
      P01 = P01p - k0 * P01p;
      P11 = P11p - k1 * P01p;
      gKP[i] = p;
      gKV[i] = v;
   }

   for(int i = I08_START; i <= last; i++)
   {
      double a14 = gATR14[i], a50 = gATR50[i];
      if(a14 <= 0.0 || a50 <= 0.0) continue;
      gMom[i]   = TanhFast((close[i] - close[i-5]) / (2.5 * a14));
      gVol[i]   = TanhFast(a14 / a50 - 1.0);
      gSlope[i] = TanhFast(gKV[i] / (1.5 * a14));
   }
}

//+------------------------------------------------------------------+
double StateLikelihood(int s, int i)
{
   double z0 = (gMom[i]   - I08_MU[s][0]) / I08_SIGMA[s][0];
   double z1 = (gVol[i]   - I08_MU[s][1]) / I08_SIGMA[s][1];
   double z2 = (gSlope[i] - I08_MU[s][2]) / I08_SIGMA[s][2];
   double e = MathExp(-0.5 * (z0*z0 + z1*z1 + z2*z2));
   return e / (I08_SIGMA[s][0] * I08_SIGMA[s][1] * I08_SIGMA[s][2]);
}

//+------------------------------------------------------------------+
// Forward filtering from the HMM prior at I08_START.
void FilterRegime(int last)
{
   double a0 = I08_PI[0] * StateLikelihood(0, I08_START);
   double a1 = I08_PI[1] * StateLikelihood(1, I08_START);
   double a2 = I08_PI[2] * StateLikelihood(2, I08_START);
   double sum = a0 + a1 + a2;
   if(sum <= 0.0) sum = 1.0;
   a0 /= sum; a1 /= sum; a2 /= sum;

   for(int i = I08_START; i <= last; i++)
   {
      if(i > I08_START)
      {
         double n0 = (a0*I08_A[0][0] + a1*I08_A[1][0] + a2*I08_A[2][0]) * StateLikelihood(0, i);
         double n1 = (a0*I08_A[0][1] + a1*I08_A[1][1] + a2*I08_A[2][1]) * StateLikelihood(1, i);
         double n2 = (a0*I08_A[0][2] + a1*I08_A[1][2] + a2*I08_A[2][2]) * StateLikelihood(2, i);
         a0 = n0; a1 = n1; a2 = n2;
         sum = a0 + a1 + a2;
         if(sum <= 0.0) sum = 1.0;
         a0 /= sum; a1 /= sum; a2 /= sum;
      }
      gPB[i] = a0; gPR[i] = a1; gPU[i] = a2;
      int st = (a2 >= a0 && a2 >= a1) ? 2 : ((a0 >= a1) ? 0 : 1);
      gState[i] = st;
   }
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
   ArraySetAsSeries(time, false);
   ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);
   ArraySetAsSeries(close, false);

   int last = rates_total - 2;  // last CLOSED bar
   if(last < I08_START + 1) return 0;

   if(rates_total != gN || last != gLastClosed || prev_calculated <= 0)
   {
      gN = rates_total;
      gLastClosed = last;
      ArrayResize(gTR, rates_total);  ArrayResize(gCS, rates_total + 1);
      ArrayResize(gATR14, rates_total); ArrayResize(gATR50, rates_total);
      ArrayResize(gKP, rates_total); ArrayResize(gKV, rates_total);
      ArrayResize(gMom, rates_total); ArrayResize(gVol, rates_total);
      ArrayResize(gSlope, rates_total);
      ArrayResize(gPB, rates_total); ArrayResize(gPR, rates_total);
      ArrayResize(gPU, rates_total); ArrayResize(gState, rates_total);

      ComputeFeatures(high, low, close, last);
      FilterRegime(last);

      for(int i = 0; i < rates_total; i++)
      {
         bufKalman[i] = EMPTY_VALUE;
         bufKColor[i] = 2;
         bufBuy[i] = EMPTY_VALUE;
         bufSell[i] = EMPTY_VALUE;
         bufPBear[i] = EMPTY_VALUE;
         bufPRange[i] = EMPTY_VALUE;
         bufPBull[i] = EMPTY_VALUE;
         bufSlope[i] = EMPTY_VALUE;
      }

      for(int i = I08_START; i <= last; i++)
      {
         int st = gState[i];
         bufKalman[i] = InpShowKalman ? gKP[i] : EMPTY_VALUE;
         bufKColor[i] = (st == 2) ? 0 : ((st == 0) ? 1 : 2);
         bufPBear[i]  = gPB[i];
         bufPRange[i] = gPR[i];
         bufPBull[i]  = gPU[i];
         bufSlope[i]  = gSlope[i];

         if(i > I08_START && InpShowArrows)
         {
            int ps = gState[i-1];
            double pad = 1.5 * gATR14[i];
            if(st == 2 && ps != 2 && gPU[i] >= InpMinProb && gPU[i] > gPB[i] * InpRatio)
               bufBuy[i] = low[i] - pad;
            if(InpAllowShort && st == 0 && ps != 0 && gPB[i] >= InpMinProb && gPB[i] > gPU[i] * InpRatio)
               bufSell[i] = high[i] + pad;
         }
      }

      int sig = (bufBuy[last] != EMPTY_VALUE) ? 1 : ((bufSell[last] != EMPTY_VALUE) ? -1 : 0);
      if(sig != 0 && gLastAlertTime != time[last])
      {
         gLastAlertTime = time[last];
         if(InpAlerts)
            Alert("EA2027-I08 ", (sig > 0 ? "BUY" : "SELL"), " regime signal on ",
                  Symbol(), " ", TimeToString(time[last]));
      }
      gLastSignal = sig;
      gLastState = gState[last];
      gLastPUp = gPU[last]; gLastPDn = gPB[last]; gLastPR = gPR[last];
      gLastSlope = gSlope[last]; gLastKalman = gKP[last];
      UpdateDashboard(time[last]);
   }

   return rates_total;
}

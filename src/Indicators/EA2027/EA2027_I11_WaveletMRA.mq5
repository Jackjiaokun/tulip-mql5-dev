//+------------------------------------------------------------------+
//| EA2027-I11 WaveletMRA                                             |
//| Serial: EA2027-I11 | Version: 1.00                                |
//| NEW TECHNIQUE: a trous redundant wavelet multi-resolution analysis|
//| (cubic B-spline) decomposes price into 4 scales -> de-noised line, |
//| multi-scale coherence, fine-scale noise share, modulus-maxima     |
//| jump markers. Direction uses the validated efficiency ratio.      |
//| Params from scripts/gpu_optimize_i11.py via <EA2027/I11Wavelet>.   |
//| HONEST NOTE: wavelet layer is informational/enhancement; coherence|
//| edge ~0 and noise gating overfit -> it claims NO extra alpha.      |
//| CLOSED bars only; no repaint, no external files.                   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 12
#property indicator_plots   3

#include <EA2027/I11Wavelet.mqh>

#property indicator_type1   DRAW_LINE
#property indicator_color1  clrGold
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrTomato
#property indicator_width2  1
#property indicator_type3   DRAW_ARROW
#property indicator_color3  clrSeaGreen
#property indicator_width3  1

input group "Wavelet MRA"
input bool   InpShowDenoised = true;   // plot the scale-4 de-noised price line
input bool   InpShowArrows   = true;   // ER direction arrows
input bool   InpAllowShort   = true;   // allow SELL on negative ER
input double InpErTh         = 0.30;   // |ER| for direction (0.30 = CUDA default; override allowed)

input group "Display"
input bool   InpShowDashboard = true;
input bool   InpAlerts        = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

double bufDenoise[], bufBuy[], bufSell[];
double bufC1[], bufC2[], bufC3[], bufC4[];      // 4 smooth approximations
double bufW1[], bufNoise[], bufCoh[], bufER[], bufJump[];

double gC0[], gC1[], gC2[], gC3[], gC4[];
double gW1[], gW2[], gW3[], gW4[];
double gER[], gNoise[], gCoh[], gJumpScore[];
int    gN = 0, gLastClosed = -1;
double gErTh = 0.30;
int    gLastSignal = 0;
double gLastCoh = 0.0, gLastNoise = 0.0, gLastER = 0.0, gLastJump = 0.0;
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I11_L" + IntegerToString(row);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 14);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 18 + row * 16);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;
   string sig = "FLAT";
   color sigc = InpNeutralColor;
   if(gLastSignal > 0) { sig = "BUY"; sigc = InpBullColor; }
   else if(gLastSignal < 0) { sig = "SELL"; sigc = InpBearColor; }
   string jt = (gLastJump >= I11_JUMP_TH) ? "JUMP!" : "normal";
   color jc = (gLastJump >= I11_JUMP_TH) ? clrOrange : InpNeutralColor;

   SetLabel(0, "EA2027-I11  WAVELET MRA COMPASS", InpNeutralColor);
   SetLabel(1, "SCALES   : 4 (a trous B-spline)", InpNeutralColor);
   SetLabel(2, "COHERENCE: " + DoubleToString(gLastCoh, 2) +
              "  (info only, no edge)", InpNeutralColor);
   SetLabel(3, "NOISE    : " + DoubleToString(gLastNoise, 3) +
              "  warn<=" + DoubleToString(I11_NOISE_TH, 3), InpNeutralColor);
   SetLabel(4, "ER       : " + DoubleToString(gLastER, 3) +
              "  (|ER|>=" + DoubleToString(gErTh, 2) + ")", InpNeutralColor);
   SetLabel(5, "JUMP     : " + jt + " " + DoubleToString(gLastJump, 2), jc);
   SetLabel(6, "OOS ER PF: " + DoubleToString(I11_TEST_PF, 3) +
              "  Sharpe " + DoubleToString(I11_TEST_SHARPE, 3), InpNeutralColor);
   SetLabel(7, "LAST SIG : " + sig, sigc);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(I11_J != 4) { Print("EA2027-I11: expects J=4, rebuild arrays if changed."); return INIT_FAILED; }
   gErTh = (InpErTh == 0.30) ? I11_ER_TH : InpErTh;  // CUDA default unless user overrides
   if(gErTh <= 0.0 || gErTh >= 1.0) return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I11 Wavelet MRA Compass");

   SetIndexBuffer(0, bufDenoise, INDICATOR_DATA);
   SetIndexBuffer(1, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(2, bufSell, INDICATOR_DATA);
   SetIndexBuffer(3, bufC1, INDICATOR_DATA);
   SetIndexBuffer(4, bufC2, INDICATOR_DATA);
   SetIndexBuffer(5, bufC3, INDICATOR_DATA);
   SetIndexBuffer(6, bufC4, INDICATOR_DATA);
   SetIndexBuffer(7, bufW1, INDICATOR_DATA);
   SetIndexBuffer(8, bufNoise, INDICATOR_DATA);
   SetIndexBuffer(9, bufCoh, INDICATOR_DATA);
   SetIndexBuffer(10, bufER, INDICATOR_DATA);
   SetIndexBuffer(11, bufJump, INDICATOR_DATA);

   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetInteger(2, PLOT_ARROW, 234);
   for(int p = 0; p < 3; p++) PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   int warm = 4*8 + I11_ER_PERIOD + 20;
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, warm);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, warm);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, warm);

   ArraySetAsSeries(bufDenoise, false); ArraySetAsSeries(bufBuy, false);
   ArraySetAsSeries(bufSell, false);   ArraySetAsSeries(bufC1, false);
   ArraySetAsSeries(bufC2, false);     ArraySetAsSeries(bufC3, false);
   ArraySetAsSeries(bufC4, false);     ArraySetAsSeries(bufW1, false);
   ArraySetAsSeries(bufNoise, false);  ArraySetAsSeries(bufCoh, false);
   ArraySetAsSeries(bufER, false);     ArraySetAsSeries(bufJump, false);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
double Clamped(const double &arr[], int i)
{
   if(i < 0) return arr[0];
   return arr[i];
}

// a trous one level: newc[t] = sum_k H[k]*prev[t - k*dilation]
// B-spline filter is symmetric: H0=H4=1/16, H1=H3=4/16, H2=6/16.
void ATrousLevel(const double &prev[], double &curr[], double &det[], int dil, int last)
{
   for(int t = 0; t <= last; t++)
   {
      double nc = I11_H0 * Clamped(prev, t)
                + I11_H1 * Clamped(prev, t - dil)
                + I11_H2 * Clamped(prev, t - 2*dil)
                + I11_H1 * Clamped(prev, t - 3*dil)
                + I11_H0 * Clamped(prev, t - 4*dil);
      curr[t] = nc;
      det[t] = prev[t] - nc;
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
   ArraySetAsSeries(close, false);
   ArraySetAsSeries(time, false);
   int last = rates_total - 2;  // last CLOSED bar
   int warm = 4*8 + I11_ER_PERIOD + 20 + 5;
   if(last < warm) return 0;

   if(rates_total != gN)
   {
      ArrayResize(gC0, rates_total); ArrayResize(gC1, rates_total);
      ArrayResize(gC2, rates_total); ArrayResize(gC3, rates_total);
      ArrayResize(gC4, rates_total);
      ArrayResize(gW1, rates_total); ArrayResize(gW2, rates_total);
      ArrayResize(gW3, rates_total); ArrayResize(gW4, rates_total);
      ArrayResize(gER, rates_total); ArrayResize(gNoise, rates_total);
      ArrayResize(gCoh, rates_total); ArrayResize(gJumpScore, rates_total);
      gN = rates_total; gLastClosed = -1;
   }
   if(last == gLastClosed && prev_calculated > 0) return rates_total;
   gLastClosed = last;

   // Clear buffers on a fresh full pass.
   if(prev_calculated <= 0)
   {
      for(int i = 0; i < rates_total; i++)
      {
         bufDenoise[i] = EMPTY_VALUE; bufBuy[i] = EMPTY_VALUE; bufSell[i] = EMPTY_VALUE;
         bufC1[i] = EMPTY_VALUE; bufC2[i] = EMPTY_VALUE; bufC3[i] = EMPTY_VALUE; bufC4[i] = EMPTY_VALUE;
         bufW1[i] = EMPTY_VALUE; bufNoise[i] = EMPTY_VALUE; bufCoh[i] = EMPTY_VALUE;
         bufER[i] = EMPTY_VALUE; bufJump[i] = EMPTY_VALUE;
      }
   }

   // Full a trous decomposition over all closed bars (deterministic, cheap).
   for(int i = 0; i <= last; i++) gC0[i] = close[i];
   ATrousLevel(gC0, gC1, gW1, 1, last);
   ATrousLevel(gC1, gC2, gW2, 2, last);
   ATrousLevel(gC2, gC3, gW3, 4, last);
   ATrousLevel(gC3, gC4, gW4, 8, last);

   // Detail-energy rolling base (50) for modulus-maxima jump score.
   double sumAbs = 0.0;
   for(int i = 0; i <= last; i++)
   {
      sumAbs += MathAbs(gW1[i]);
      if(i >= 50) sumAbs -= MathAbs(gW1[i-50]);
      double base = (i >= 49) ? sumAbs / 50.0 : (sumAbs / (i+1.0));
      gJumpScore[i] = MathAbs(gW1[i]) / MathMax(base, 1e-9);
   }

   // Per-bar features.
   for(int t = warm; t <= last; t++)
   {
      // Multi-scale direction votes and coherence.
      double s = 0.0;
      if(gC1[t] > gC1[t-I11_LAG]) s += 1.0; else if(gC1[t] < gC1[t-I11_LAG]) s -= 1.0;
      if(gC2[t] > gC2[t-I11_LAG]) s += 1.0; else if(gC2[t] < gC2[t-I11_LAG]) s -= 1.0;
      if(gC3[t] > gC3[t-I11_LAG]) s += 1.0; else if(gC3[t] < gC3[t-I11_LAG]) s -= 1.0;
      if(gC4[t] > gC4[t-I11_LAG]) s += 1.0; else if(gC4[t] < gC4[t-I11_LAG]) s -= 1.0;
      double coh = MathAbs(s) / 4.0;
      gCoh[t] = coh;

      // Fine-scale noise share = |w1| / sum_j |wj|
      double wsum = MathAbs(gW1[t]) + MathAbs(gW2[t]) + MathAbs(gW3[t]) + MathAbs(gW4[t]);
      double noise = (wsum > 0.0) ? MathAbs(gW1[t]) / wsum : 0.0;
      gNoise[t] = noise;

      // Kaufman efficiency ratio (direction edge).
      double path = 0.0;
      for(int j = t - I11_ER_PERIOD + 1; j <= t; j++) path += MathAbs(close[j] - close[j-1]);
      path /= I11_ER_PERIOD;
      double delta = close[t] - close[t - I11_ER_PERIOD];
      double ER = (path > 0.0) ? MathMax(-1.0, MathMin(1.0, delta / path)) : 0.0;
      gER[t] = ER;

      // Outputs (hidden buffers 3-11 for EA iCustom).
      bufC1[t] = gC1[t]; bufC2[t] = gC2[t]; bufC3[t] = gC3[t]; bufC4[t] = gC4[t];
      bufW1[t] = gW1[t]; bufNoise[t] = noise; bufCoh[t] = coh; bufER[t] = ER;
      bufJump[t] = gJumpScore[t];
      bufDenoise[t] = InpShowDenoised ? gC4[t] : EMPTY_VALUE;

      int dir = 0;
      if(ER >= gErTh) dir = 1;
      else if(ER <= -gErTh && InpAllowShort) dir = -1;
      bufBuy[t] = EMPTY_VALUE; bufSell[t] = EMPTY_VALUE;
      if(InpShowArrows && dir > 0) bufBuy[t] = low[t] - 2.0*_Point;
      else if(InpShowArrows && dir < 0) bufSell[t] = high[t] + 2.0*_Point;
   }

   // last closed bar stats / alerts
   gLastCoh = gCoh[last]; gLastNoise = gNoise[last];
   gLastER = gER[last]; gLastJump = gJumpScore[last];
   int sig = (bufBuy[last] != EMPTY_VALUE) ? 1 : ((bufSell[last] != EMPTY_VALUE) ? -1 : 0);
   if(sig != 0 && gLastAlertTime != time[last])
   {
      gLastAlertTime = time[last];
      if(InpAlerts) Alert("EA2027-I11 ", (sig > 0 ? "BUY" : "SELL"), " ",
                          Symbol(), " ", TimeToString(time[last]));
   }
   gLastSignal = sig;
   UpdateDashboard(time[last]);
   return rates_total;
}

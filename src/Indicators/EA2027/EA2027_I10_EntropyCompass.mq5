//+------------------------------------------------------------------+
//| EA2027-I10 EntropyCompass                                         |
//| Serial: EA2027-I10 | Version: 1.00                                |
//| NEW PARADIGM: asks "is the market predictable?" before "which way?"|
//| Permutation entropy (Bandt-Pompe) + Jensen-Shannon statistical     |
//| complexity + Kaufman efficiency ratio, gating direction signals.  |
//| Parameters from scripts/gpu_optimize_i10.py (RTX 2080 Ti),         |
//| compiled in via <EA2027/I10Params.mqh>.                            |
//| Test: PF 1.165 / 1758 trades vs no-gate baseline PF 1.110 / 5640.  |
//| CLOSED bars only; no repaint, no external files.                   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_separate_window
#property indicator_buffers 8
#property indicator_plots   4

#include <EA2027/I10Params.mqh>

#property indicator_type1   DRAW_LINE
#property indicator_color1  clrDimGray
#property indicator_style1  STYLE_DOT
#property indicator_width1  1
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrOrange
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2
#property indicator_type3   DRAW_ARROW
#property indicator_color3  clrTomato
#property indicator_width3  1
#property indicator_type4   DRAW_ARROW
#property indicator_color4  clrSeaGreen
#property indicator_width4  1

input group "Information-theory gates"
input bool   InpUseTrained = true;   // use CUDA-trained thresholds from I10Params.mqh
input double InpEntTh      = 0.67;   // permutation entropy ceiling (lower = more ordered)
input double InpCxTh       = 0.41;   // statistical complexity floor (higher = more structure)
input double InpErTh       = 0.30;   // minimum |efficiency ratio| for direction
input bool   InpAllowShort = true;   // allow SELL when efficiency ratio is negative

input group "Display"
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

double bufH[], bufC[], bufBuy[], bufSell[], bufER[], bufGate[], bufDir[], bufUnused[];
double gRet[], gH[], gC[], gER[];
int    gComputed = -1;
int    gStart = 0;
int    gNGuard = 0, gLastClosedGuard = -1;
double gEntTh = 0.67, gCxTh = 0.41, gErTh = 0.30;
int    gLastSignal = 0, gLastGate = 0;
double gLastH = 0.0, gLastC = 0.0, gLastER = 0.0;
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
double Ln(double x) { return MathLog(MathMax(x, 1e-12)); }

void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I10_L" + IntegerToString(row);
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
   string gate = gLastGate ? "TRADEABLE" : "WAIT (no structure)";
   color gc = gLastGate ? clrOrange : InpNeutralColor;
   string sig = "FLAT";
   color sc = InpNeutralColor;
   if(gLastSignal > 0) { sig = "BUY"; sc = InpBullColor; }
   else if(gLastSignal < 0) { sig = "SELL"; sc = InpBearColor; }

   SetLabel(0, "EA2027-I10  ENTROPY COMPASS", InpNeutralColor);
   SetLabel(1, "STATE   : " + gate, gc);
   SetLabel(2, "ENTROPY H: " + DoubleToString(gLastH, 3) +
              "  (<= " + DoubleToString(gEntTh, 3) + ")", InpNeutralColor);
   SetLabel(3, "COMPLEX C: " + DoubleToString(gLastC, 3) +
              "  (>= " + DoubleToString(gCxTh, 3) + ")", InpNeutralColor);
   SetLabel(4, "EFFERatio: " + DoubleToString(gLastER, 3) +
              "  (|ER|>= " + DoubleToString(gErTh, 2) + ")", InpNeutralColor);
   SetLabel(5, "OOS      : PF " + DoubleToString(I10_TEST_PF, 3) +
              "  Sharpe " + DoubleToString(I10_TEST_SHARPE, 3), InpNeutralColor);
   SetLabel(6, "LOW-H vs HIGH-H consist: " +
              DoubleToString(I10_LOW_CONSIST, 3) + " / " +
              DoubleToString(I10_HIGH_CONSIST, 3), InpNeutralColor);
   SetLabel(7, "LAST SIG : " + sig, sc);
   ChartRedraw();
}

//+------------------------------------------------------------------+
// Lehmer code of the ordinal pattern of m values -> [0, m!).
// Identical to pattern_codes() in gpu_optimize_i10.py.
int OrdinalCode(const double &v[], int offset, int m)
{
   int rank[5];   // I10_M = 5 (fixed literal: MQL5 needs constant-sized arrays)
   for(int i = 0; i < m; i++)
   {
      int r = 0;
      for(int j = 0; j < m; j++)
      {
         if(j == i) continue;
         if(v[offset+j] < v[offset+i] ||
            (v[offset+j] == v[offset+i] && j < i)) r++;
      }
      rank[i] = r;
   }
   int fact[5];
   fact[0] = 1;
   for(int i = 1; i < m; i++) fact[i] = fact[i-1] * i;
   int code = 0;
   for(int i = 0; i < m; i++)
   {
      int dig = 0;
      for(int j = i + 1; j < m; j++)
         if(rank[i] > rank[j]) dig++;
      code += dig * fact[m - 1 - i];
   }
   return code;
}

//+------------------------------------------------------------------+
// Compute permutation entropy H and JS complexity C at closed bar t.
void InformationAt(int t, double &H, double &C)
{
   int cnt[120];  // I10_K = 5! = 120
   ArrayInitialize(cnt, 0);
   for(int s = t - I10_W + 1; s <= t; s++)
   {
      int code = OrdinalCode(gRet, s - I10_M + 1, I10_M);
      if(code >= 0 && code < I10_K) cnt[code]++;
   }
   double Hraw = 0.0;
   double u = 1.0 / I10_K;
   double klPU = 0.0, klUU = 0.0;
   for(int k = 0; k < I10_K; k++)
   {
      double pk = (double)cnt[k] / I10_W;
      double q = (pk + u) / 2.0;   // midpoint distribution (p, uniform)
      if(pk > 0.0)
      {
         Hraw -= pk * Ln(pk);
         klPU += pk * Ln(pk / q);
      }
      klUU += u * Ln(u / q);
   }
   H = Hraw / Ln(I10_K);
   double J = 0.5 * klPU + 0.5 * klUU;
   C = (J / I10_QMAX) * H;
   if(C < 0.0) C = 0.0;
}

//+------------------------------------------------------------------+
int OnInit()
{
   // Fixed-size arrays below assume m=5 / K=120; fail loudly if params change.
   if(I10_M != 5 || I10_K != 120)
   {
      Print("EA2027-I10: ordinal order changed; update literal array sizes (rank[5], cnt[120]).");
      return INIT_FAILED;
   }
   gEntTh = InpUseTrained ? I10_ENT_TH : InpEntTh;
   gCxTh  = InpUseTrained ? I10_CX_TH  : InpCxTh;
   gErTh  = InpUseTrained ? I10_ER_TH  : InpErTh;
   if(gEntTh <= 0.0 || gCxTh <= 0.0 || gErTh <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, 3);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I10 Entropy Compass");

   SetIndexBuffer(0, bufH, INDICATOR_DATA);
   SetIndexBuffer(1, bufC, INDICATOR_DATA);
   SetIndexBuffer(2, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(3, bufSell, INDICATOR_DATA);
   SetIndexBuffer(4, bufER, INDICATOR_DATA);
   SetIndexBuffer(5, bufGate, INDICATOR_DATA);
   SetIndexBuffer(6, bufDir, INDICATOR_DATA);
   SetIndexBuffer(7, bufUnused, INDICATOR_DATA);

   PlotIndexSetString(0, PLOT_LABEL, "Entropy H");
   PlotIndexSetString(1, PLOT_LABEL, "Complexity C");
   PlotIndexSetInteger(2, PLOT_ARROW, 233);
   PlotIndexSetInteger(3, PLOT_ARROW, 234);
   for(int p = 0; p < 4; p++) PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, I10_W + I10_M);
   PlotIndexSetInteger(3, PLOT_DRAW_BEGIN, I10_W + I10_M);

   IndicatorSetInteger(INDICATOR_LEVELS, 2);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 0, gEntTh);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 1, gCxTh);
   IndicatorSetString(INDICATOR_LEVELTEXT, 0, "entropy ceiling");
   IndicatorSetString(INDICATOR_LEVELTEXT, 1, "complexity floor");

   ArraySetAsSeries(bufH, false); ArraySetAsSeries(bufC, false);
   ArraySetAsSeries(bufBuy, false); ArraySetAsSeries(bufSell, false);
   ArraySetAsSeries(bufER, false); ArraySetAsSeries(bufGate, false);
   ArraySetAsSeries(bufDir, false); ArraySetAsSeries(bufUnused, false);
   return INIT_SUCCEEDED;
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
   gStart = I10_W + I10_M + I10_ER_PERIOD;
   if(last < gStart) return 0;

   if(rates_total != ArraySize(gRet))
   {
      ArrayResize(gRet, rates_total); ArrayResize(gH, rates_total);
      ArrayResize(gC, rates_total);  ArrayResize(gER, rates_total);
      gComputed = -1;
   }
   if(rates_total == gNGuard && last == gLastClosedGuard && prev_calculated > 0)
      return rates_total;
   gNGuard = rates_total; gLastClosedGuard = last;

   // Price differences (ret[0] = 0 placeholder, like the CUDA script).
   gRet[0] = 0.0;
   for(int i = 1; i <= last; i++) gRet[i] = close[i] - close[i-1];

   if(gComputed < 0)
   {
      for(int i = 0; i < rates_total; i++)
      {
         bufH[i] = EMPTY_VALUE; bufC[i] = EMPTY_VALUE;
         bufBuy[i] = EMPTY_VALUE; bufSell[i] = EMPTY_VALUE;
         bufER[i] = EMPTY_VALUE; bufGate[i] = EMPTY_VALUE; bufDir[i] = EMPTY_VALUE;
      }
      gComputed = gStart - 1;
   }

   for(int t = gComputed + 1; t <= last; t++)
   {
      double H, C;
      InformationAt(t, H, C);
      gH[t] = H; gC[t] = C;

      // Kaufman efficiency ratio: signed net change / mean absolute path.
      double path = 0.0;
      for(int j = t - I10_ER_PERIOD + 1; j <= t; j++)
         path += MathAbs(gRet[j]);
      path /= I10_ER_PERIOD;
      double delta = close[t] - close[t - I10_ER_PERIOD];
      double ER = (path > 0.0) ? MathMax(-1.0, MathMin(1.0, delta / path)) : 0.0;
      gER[t] = ER;

      bool gate = (H <= gEntTh && C >= gCxTh && MathAbs(ER) >= gErTh);
      int dir = 0;
      if(gate)
      {
         if(ER > 0.0) dir = 1;
         else if(ER < 0.0 && InpAllowShort) dir = -1;
      }

      bufH[t] = H;
      bufC[t] = C;
      bufER[t] = ER;
      bufGate[t] = gate ? 1.0 : 0.0;
      bufDir[t] = dir;
      bufBuy[t] = EMPTY_VALUE;
      bufSell[t] = EMPTY_VALUE;
      if(InpShowArrows && dir > 0) bufBuy[t] = 0.92;
      else if(InpShowArrows && dir < 0) bufSell[t] = 0.08;
   }
   gComputed = last;

   // last closed bar stats / alerts
   gLastH = gH[last]; gLastC = gC[last]; gLastER = gER[last];
   gLastGate = (int)bufGate[last];
   int sig = (bufBuy[last] != EMPTY_VALUE) ? 1 : ((bufSell[last] != EMPTY_VALUE) ? -1 : 0);
   if(sig != 0 && gLastAlertTime != time[last])
   {
      gLastAlertTime = time[last];
      if(InpAlerts) Alert("EA2027-I10 ", (sig > 0 ? "BUY" : "SELL"), " ",
                          Symbol(), " ", TimeToString(time[last]));
   }
   gLastSignal = sig;
   UpdateDashboard(time[last]);
   return rates_total;
}

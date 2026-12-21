//+------------------------------------------------------------------+
//| EA2027-I12 TechFusionConfluence                                   |
//| Serial: EA2027-I12 | Version: 1.00                                |
//| MULTI-TECHNIQUE FUSION: 5 independent technique votes, each proven|
//| separately, combined by agreement count (NOT fitted free weights).|
//|   HMM regime (I08) / Efficiency ratio / Swing structure /         |
//|   Multi-factor / Momentum. Permutation-entropy gate (I10) decides |
//|   whether the market is predictable at all. VolPos vote DROPPED    |
//|   (OOS PF 0.917 < 1, no edge).                                     |
//| Params from scripts/gpu_optimize_i12.py via <EA2027/I12Fusion>.   |
//| Test: PF 1.252 / Sharpe 0.381 / 1261 trades > ER baseline 1.165.  |
//| CLOSED bars only; no repaint, no external files.                   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 12
#property indicator_plots   3

#include <EA2027/I08HMM.mqh>
#include <EA2027/I10Params.mqh>
#include <EA2027/I12Fusion.mqh>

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

input group "Fusion"
input bool   InpShowDenoised = true;   // show EMA20 de-noised reference line
input bool   InpShowArrows   = true;
input bool   InpAllowShort   = true;
input int    InpNeed         = 2;  // required agreeing votes (2 = CUDA default; override allowed)

input group "Display"
input bool   InpShowDashboard = true;
input bool   InpAlerts        = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

#define I12_WARM 60
#define I12_NVOTE 5

double bufLine[], bufBuy[], bufSell[];
double bufV0[], bufV1[], bufV2[], bufV3[], bufV4[], bufNet[];  // 5 votes + net
double bufGate[], bufEnt[], bufCx[];

// caches
double gATR14[], gATR50[], gCS[], gKV[];
double gE20[], gE50[], gSD20[], gHI20[], gLO20[], gMA20V[];
double gMom5[], gVolS[], gKSlope[], gPos20[], gZrev[], gM20[], gTrend[], gRet[];
double gPB[], gPR[], gPU[], gH[], gCx[];
int    gReg[];
int    gN = 0, gLastClosed = -1;
int    gNeed = 2;
int    gLastNet = 0, gLastSignal = 0;
double gLastH = 0.0, gLastCx = 0.0;
int    gLastVotes[5];
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
double TanhFast(double x)
{
   if(x > 10.0) return 1.0;
   if(x < -10.0) return -1.0;
   double e = MathExp(2.0*x);
   return (e-1.0)/(e+1.0);
}
double Ln(double x) { return MathLog(MathMax(x, 1e-12)); }

void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I12_L" + IntegerToString(row);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 14);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 18 + row * 16);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

string VoteStr(int v)
{
   if(v > 0) return "LONG";
   if(v < 0) return "SHORT";
   return "----";
}

void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;
   string gate = (gLastH <= I12_ENT_TH && gLastCx >= I12_CX_TH) ? "PREDICTABLE" : "WAIT (no structure)";
   color gc = (gLastH <= I12_ENT_TH && gLastCx >= I12_CX_TH) ? clrOrange : InpNeutralColor;
   string sig = "FLAT";
   color sc = InpNeutralColor;
   if(gLastSignal > 0) { sig = "BUY"; sc = InpBullColor; }
   else if(gLastSignal < 0) { sig = "SELL"; sc = InpBearColor; }

   SetLabel(0, "EA2027-I12  TECH FUSION CONFLUENCE", InpNeutralColor);
   SetLabel(1, "GATE    : " + gate + "  H=" + DoubleToString(gLastH,2) +
              " C=" + DoubleToString(gLastCx,2), gc);
   SetLabel(2, "HMM     : " + VoteStr(gLastVotes[0]) +
              "   ER    : " + VoteStr(gLastVotes[1]), InpNeutralColor);
   SetLabel(3, "STRUCT  : " + VoteStr(gLastVotes[2]) +
              "   MF    : " + VoteStr(gLastVotes[3]), InpNeutralColor);
   SetLabel(4, "MOM     : " + VoteStr(gLastVotes[4]) +
              "   VolPos: DROPPED", InpNeutralColor);
   SetLabel(5, "NET VOTES: " + IntegerToString(gLastNet) +
              "  need " + IntegerToString(gNeed), InpNeutralColor);
   SetLabel(6, "OOS PF  : " + DoubleToString(I12_TEST_PF,3) +
              "  (ER base " + DoubleToString(I12_BASE_PF,3) + ")", InpNeutralColor);
   SetLabel(7, "LAST SIG: " + sig, sc);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   gNeed = (InpNeed == 2) ? I12_NEED : InpNeed;  // CUDA default unless overridden
   if(gNeed < 1 || gNeed > I12_NVOTE) return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I12 Tech Fusion Confluence");

   SetIndexBuffer(0, bufLine, INDICATOR_DATA);
   SetIndexBuffer(1, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(2, bufSell, INDICATOR_DATA);
   SetIndexBuffer(3, bufV0, INDICATOR_DATA);
   SetIndexBuffer(4, bufV1, INDICATOR_DATA);
   SetIndexBuffer(5, bufV2, INDICATOR_DATA);
   SetIndexBuffer(6, bufV3, INDICATOR_DATA);
   SetIndexBuffer(7, bufV4, INDICATOR_DATA);
   SetIndexBuffer(8, bufNet, INDICATOR_DATA);
   SetIndexBuffer(9, bufGate, INDICATOR_DATA);
   SetIndexBuffer(10, bufEnt, INDICATOR_DATA);
   SetIndexBuffer(11, bufCx, INDICATOR_DATA);

   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetInteger(2, PLOT_ARROW, 234);
   for(int p = 0; p < 3; p++) PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, I12_WARM);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, I12_WARM);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, I12_WARM);

   ArraySetAsSeries(bufLine,false); ArraySetAsSeries(bufBuy,false);
   ArraySetAsSeries(bufSell,false); ArraySetAsSeries(bufV0,false);
   ArraySetAsSeries(bufV1,false); ArraySetAsSeries(bufV2,false);
   ArraySetAsSeries(bufV3,false); ArraySetAsSeries(bufV4,false);
   ArraySetAsSeries(bufNet,false); ArraySetAsSeries(bufGate,false);
   ArraySetAsSeries(bufEnt,false); ArraySetAsSeries(bufCx,false);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
// Ordinal pattern Lehmer code for one length-m window (m=5, K=120).
int OrdinalCode(const double &v[], int off, int m)
{
   int rank[5];
   for(int i = 0; i < m; i++)
   {
      int r = 0;
      for(int j = 0; j < m; j++)
      {
         if(j == i) continue;
         if(v[off+j] < v[off+i] || (v[off+j] == v[off+i] && j < i)) r++;
      }
      rank[i] = r;
   }
   int fact[5]; fact[0] = 1;
   for(int i = 1; i < m; i++) fact[i] = fact[i-1]*i;
   int code = 0;
   for(int i = 0; i < m; i++)
   {
      int dig = 0;
      for(int j = i+1; j < m; j++) if(rank[i] > rank[j]) dig++;
      code += dig*fact[m-1-i];
   }
   return code;
}

// permutation entropy H and JS complexity C at bar t (window W=30 of returns)
void InfoAt(int t, double &H, double &C)
{
   int cnt[120]; ArrayInitialize(cnt, 0);
   for(int s = t - I10_W + 1; s <= t; s++)
   {
      int code = OrdinalCode(gRet, s - I10_M + 1, I10_M);
      if(code >= 0 && code < I10_K) cnt[code]++;
   }
   double Hraw = 0.0, u = 1.0/I10_K, klPU = 0.0, klUU = 0.0;
   for(int k = 0; k < I10_K; k++)
   {
      double pk = (double)cnt[k]/I10_W;
      double q = (pk+u)/2.0;
      if(pk > 0.0) { Hraw -= pk*Ln(pk); klPU += pk*Ln(pk/q); }
      klUU += u*Ln(u/q);
   }
   H = Hraw/Ln(I10_K);
   double J = 0.5*klPU + 0.5*klUU;
   C = (J/I10_QMAX)*H;
   if(C < 0.0) C = 0.0;
}

double LikeHMM(int s, int i)
{
   // observation = [mom5, volstate, kalman slope]
   double z0 = (gMom5[i]-I08_MU[s][0])/I08_SIGMA[s][0];
   double z1 = (gVolS[i]-I08_MU[s][1])/I08_SIGMA[s][1];
   double z2 = (gKSlope[i]-I08_MU[s][2])/I08_SIGMA[s][2];
   return MathExp(-0.5*(z0*z0+z1*z1+z2*z2)) /
          (I08_SIGMA[s][0]*I08_SIGMA[s][1]*I08_SIGMA[s][2]);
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
   ArraySetAsSeries(close,false); ArraySetAsSeries(high,false);
   ArraySetAsSeries(low,false);  ArraySetAsSeries(time,false);
   ArraySetAsSeries(tick_volume,false);
   int last = rates_total - 2;  // last CLOSED bar
   if(last < I12_WARM + I10_W) return 0;
   if(rates_total == gN && last == gLastClosed && prev_calculated > 0) return rates_total;
   gN = rates_total; gLastClosed = last;

   ArrayResize(gATR14,rates_total); ArrayResize(gATR50,rates_total);
   ArrayResize(gCS,rates_total+1); ArrayResize(gKV,rates_total);
   ArrayResize(gE20,rates_total); ArrayResize(gE50,rates_total);
   ArrayResize(gSD20,rates_total); ArrayResize(gHI20,rates_total);
   ArrayResize(gLO20,rates_total); ArrayResize(gMA20V,rates_total);
   ArrayResize(gMom5,rates_total); ArrayResize(gVolS,rates_total);
   ArrayResize(gKSlope,rates_total); ArrayResize(gPos20,rates_total);
   ArrayResize(gZrev,rates_total); ArrayResize(gM20,rates_total);
   ArrayResize(gTrend,rates_total); ArrayResize(gRet,rates_total);
   ArrayResize(gPB,rates_total); ArrayResize(gPR,rates_total);
   ArrayResize(gPU,rates_total); ArrayResize(gH,rates_total);
   ArrayResize(gCx,rates_total);  ArrayResize(gReg,rates_total);

   // clear
   for(int i=0;i<rates_total;i++)
   {
      bufLine[i]=EMPTY_VALUE; bufBuy[i]=EMPTY_VALUE; bufSell[i]=EMPTY_VALUE;
      bufV0[i]=EMPTY_VALUE; bufV1[i]=EMPTY_VALUE; bufV2[i]=EMPTY_VALUE;
      bufV3[i]=EMPTY_VALUE; bufV4[i]=EMPTY_VALUE; bufNet[i]=EMPTY_VALUE;
      bufGate[i]=EMPTY_VALUE; bufEnt[i]=EMPTY_VALUE; bufCx[i]=EMPTY_VALUE;
   }

   // ATR / returns
   double tr = high[0]-low[0];
   gCS[0]=0.0; gRet[0]=0.0;
   for(int i=0;i<=last;i++)
   {
      if(i>0)
      {
         double pc=close[i-1];
         tr=MathMax(high[i]-low[i],MathMax(MathAbs(high[i]-pc),MathAbs(low[i]-pc)));
         gRet[i]=close[i]-close[i-1];
      }
      gCS[i+1]=gCS[i]+tr;
      if(i>=13) gATR14[i]=(gCS[i+1]-gCS[i-13])/14.0;
      if(i>=49) gATR50[i]=(gCS[i+1]-gCS[i-49])/50.0;
   }

   // Kalman slope
   double p=close[0], v=0.0, P00=10.0, P01=0.0, P11=1.0;
   for(int i=0;i<=last;i++)
   {
      double pp=p+v;
      double P00p=P00+2*P01+P11+I08_KAL_QP, P01p=P01+P11, P11p=P11+I08_KAL_QV;
      double inn=close[i]-pp, s=P00p+I08_KAL_R;
      double k0=P00p/s, k1=P01p/s;
      p=pp+k0*inn; v=v+k1*inn;
      P00=P00p-k0*P00p; P01=P01p-k0*P01p; P11=P11p-k1*P01p;
      gKV[i]=v;
   }

   // EMA / std / channel / volume MA
   double a20=2.0/21.0, a50e=2.0/51.0;
   gE20[0]=close[0]; gE50[0]=close[0];
   for(int i=1;i<=last;i++)
   {
      gE20[i]=a20*close[i]+(1-a20)*gE20[i-1];
      gE50[i]=a50e*close[i]+(1-a50e)*gE50[i-1];
   }
   for(int i=0;i<=last;i++)
   {
      double s=0.0, mn=close[i], mx=close[i], vs=0.0;
      for(int j=i-19;j<=i;j++)
      {
         int k=(j<0)?0:j;
         s+=close[k]; mn=MathMin(mn,low[k]); mx=MathMax(mx,high[k]); vs+=(double)tick_volume[k];
      }
      double mean=s/20.0, var=0.0;
      for(int j=i-19;j<=i;j++){ int k=(j<0)?0:j; var+=(close[k]-mean)*(close[k]-mean); }
      gSD20[i]=MathSqrt(var/20.0); gLO20[i]=mn; gHI20[i]=mx; gMA20V[i]=vs/20.0;
   }

   // factors
   for(int i=I12_WARM;i<=last;i++)
   {
      double a14=gATR14[i], a50=gATR50[i];
      if(a14<=0.0||a50<=0.0) continue;
      gMom5[i]=TanhFast((close[i]-close[i-5])/(2.5*a14));
      gVolS[i]=TanhFast(a14/a50-1.0);
      gKSlope[i]=TanhFast(gKV[i]/(1.5*a14));
      gPos20[i]=2.0*(close[i]-gLO20[i])/MathMax(gHI20[i]-gLO20[i],_Point)-1.0;
      gZrev[i]=-TanhFast((close[i]-gE20[i])/(2.0*MathMax(gSD20[i],_Point)));
      gM20[i]=TanhFast((close[i]-close[i-20])/(5.0*a14));
      gTrend[i]=TanhFast((gE20[i]-gE50[i])/(2.0*a14));
   }

   // HMM forward filter + 5 votes + gate (only closed bars)
   double a0=0,a1=0,a2=0; bool init=false;
   for(int i=I12_WARM;i<=last;i++)
   {
      // HMM regime
      double l0=LikeHMM(0,i), l1=LikeHMM(1,i), l2=LikeHMM(2,i);
      if(!init){ a0=I08_PI[0]*l0; a1=I08_PI[1]*l1; a2=I08_PI[2]*l2; init=true; }
      else
      {
         double n0=(a0*I08_A[0][0]+a1*I08_A[1][0]+a2*I08_A[2][0])*l0;
         double n1=(a0*I08_A[0][1]+a1*I08_A[1][1]+a2*I08_A[2][1])*l1;
         double n2=(a0*I08_A[0][2]+a1*I08_A[1][2]+a2*I08_A[2][2])*l2;
         a0=n0;a1=n1;a2=n2;
      }
      double sm=a0+a1+a2; if(sm<=0.0) sm=1.0;
      a0/=sm;a1/=sm;a2/=sm;
      gPB[i]=a0; gPR[i]=a1; gPU[i]=a2;
      int reg=(a2>=a0&&a2>=a1)?2:((a0>=a1)?0:1);
      gReg[i]=reg;

      int v0=(reg==2)?1:((reg==0)?-1:0);

      // ER vote
      double path=0.0;
      for(int j=i-19;j<=i;j++) path+=MathAbs(close[j]-close[j-1]);
      path/=20.0;
      double er=(path>0.0)?MathMax(-1.0,MathMin(1.0,(close[i]-close[i-20])/path)):0.0;
      int v1=(er>=I12_ER_TH)?1:((er<=-I12_ER_TH)?-1:0);

      // swing structure vote: confirm 3-bar swings, compare last two highs/lows
      int v2=0;
      if(i>=I12_WARM+8)
      {
         double sh1=-1, sh2=-1, sl1=-1, sl2=-1;
         for(int s=I12_WARM;s<=i-3;s++)
         {
            bool isH=true, isL=true;
            for(int k=s-3;k<=s+3;k++)
            {
               if(k==s) continue;
               if(high[k]>=high[s]) isH=false;
               if(low[k]<=low[s]) isL=false;
            }
            if(isH){ sh2=sh1; sh1=high[s]; }
            if(isL){ sl2=sl1; sl1=low[s]; }
         }
         if(sh1>0&&sh2>0&&sl1>0&&sl2>0)
         {
            if(sh1>sh2&&sl1>sl2) v2=1;
            else if(sh1<sh2&&sl1<sl2) v2=-1;
         }
      }

      // multi-factor vote
      double mf=(gTrend[i]+gMom5[i]+gPos20[i]+gZrev[i])/4.0;
      int v3=(mf>=I12_MF_TH)?1:((mf<=-I12_MF_TH)?-1:0);

      // momentum vote
      double ms=0.5*gTrend[i]+0.5*gM20[i];
      int v4=(ms>=I12_MOM_TH)?1:((ms<=-I12_MOM_TH)?-1:0);

      // info-theory gate
      double H,C; InfoAt(i,H,C);
      gH[i]=H; gCx[i]=C;
      bool pass=(H<=I12_ENT_TH&&C>=I12_CX_TH);

      int net=v0+v1+v2+v3+v4;
      bufV0[i]=v0; bufV1[i]=v1; bufV2[i]=v2; bufV3[i]=v3; bufV4[i]=v4;
      bufNet[i]=net; bufGate[i]=pass?1.0:0.0;
      bufEnt[i]=H; bufCx[i]=C;
      bufLine[i]=InpShowDenoised?gE20[i]:EMPTY_VALUE;

      int dir=0;
      if(pass&&net>=gNeed) dir=1;
      else if(pass&&net<=-gNeed&&InpAllowShort) dir=-1;
      bufBuy[i]=EMPTY_VALUE; bufSell[i]=EMPTY_VALUE;
      if(InpShowArrows&&dir>0) bufBuy[i]=low[i]-_Point;
      else if(InpShowArrows&&dir<0) bufSell[i]=high[i]+_Point;

      if(i==last)
      {
         gLastNet=net; gLastH=H; gLastCx=C;
         gLastVotes[0]=v0; gLastVotes[1]=v1; gLastVotes[2]=v2;
         gLastVotes[3]=v3; gLastVotes[4]=v4;
         gLastSignal=dir;
      }
   }

   if(gLastAlertTime!=time[last] && gLastSignal!=0)
   {
      gLastAlertTime=time[last];
      if(InpAlerts) Alert("EA2027-I12 ",(gLastSignal>0?"BUY":"SELL")," ",
                          Symbol()," ",TimeToString(time[last]));
   }
   UpdateDashboard(time[last]);
   return rates_total;
}

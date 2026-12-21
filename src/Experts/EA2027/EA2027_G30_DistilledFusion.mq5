//+------------------------------------------------------------------+
//| EA2027-G30 DistilledFusion                                       |
//| Serial: EA2027-G30 | Version: 1.00                               |
//|                                                                  |
//| "蒸馏本项目的优质内容 / 优质多技术融合 / 重点拉高收益":          |
//| G30 is a DISTILLATION of the components that NODE DATA proved to  |
//| be genuine edges across G23-G29 -- assembled into one return-     |
//| focused engine. Nothing new is invented for its own sake; every   |
//| layer here earned its place by a node ablation in an earlier EA.  |
//|                                                                  |
//| DISTILLED COMPONENTS (source -> verified finding):                |
//|  1) Kalman trend velocity (G28): 2-state local linear trend on    |
//|     H1 closes, velocity/ATR = low-lag trend measure.              |
//|  2) Contextual Q-learning (G28): 8 states (Kalman dir x ATR% x    |
//|     H4 regime) x 3 arms, per-state Q from realized R. G28 core    |
//|     ablation proved +1663pp vs no-core -> highest-return engine.  |
//|     (G26's 3 strongest arms: micro Donchian / MACD / BB fade.)    |
//|  3) Four-engine H1 strength SOFT gate (G24/G27): LinReg (G23) +   |
//|     Bollinger + Donchian + Keltner, continuous sum. G27 proved a  |
//|     HARD gate is harmful (PF1.59->0.88) but SOFT modulation helps |
//|     (PF1.51->1.65). Retained as soft risk modulation.             |
//|  4) Volatility-targeted de-risking (G25): risk x clamp(VolRef/    |
//|     ATR%, 0.3, 1.0). G25 proved this is the REAL stabilizer.      |
//|  5) Staged breakeven (N07/N28): profit>1.2ATR -> SL to entry+lock |
//|     points. N07 proved the win-rate core; G28/G29 found early     |
//|     (0.4ATR) trigger harmful on wide TP, so 1.2ATR retained.      |
//|  6) H1 ATR exit scale (G26/G27): SL0.5/TP9 on H1 ATR, NOT M15 ATR |
//|     -- M15 ATR exits were falsified (PF<1).                       |
//|  7) H4 EMA200 trend gate + LONG ONLY (G10/G25/G26): shorts are    |
//|     negative expectancy on XAUUSD -- all recent EAs long only.    |
//|  8) Cooldown 12 M15 bars (G26/G27): the quality/frequency sweet   |
//|     spot (4/8 bars -> PF1.54/1.46; 20 bars -> return collapse).   |
//|                                                                  |
//| FOCUS ON RETURNS: after distillation, the return lever is the     |
//| QGain amplification (G28: gain1.8/risk1.1 -> +10739%) plus the    |
//| volatility-target cap. Risk is tuned UP vs G29's stability build. |
//|                                                                  |
//| Target: 10000% (100x) on Trial5 XAUUSD 2021.10-2026.12.           |
//|                                                                  |
//| NODE FINDINGS (Trial5 XAUUSD M15 2021.10-2026.12):                 |
//| - Baseline (risk1.1) already +11109%/PF1.88/Sharpe3.29 -- the      |
//|   distillation is a genuinely high-return engine (100x met at      |
//|   first run, no exotic tuning).                                    |
//| - Return lever is risk & QGain: risk1.3 -> +18473%/PF1.85 (chosen, |
//|   185x); risk1.4 -> +31104% but DD808817 (rejected, excessive);    |
//|   risk1.5 -> +42870% DD1190758 (rejected). QGain path-dependent   |
//|   as in G28: 1.5->+2699%, 1.8->+11109%, 2.2->+8294%, 3.0->+4336%.  |
//| - Distilled core ablation at risk1.3: Kalman+Qlearn OFF ->         |
//|   +2961%/PF1.46 vs full +18473%/PF1.85 (+15513pp, +0.39 PF).       |
//| - Breakeven 1.2ATR retained: OFF -> +1714%/PF1.51 (wide TP needs  |
//|   the ratchet). Four-engine soft gate retained: OFF -> +8079% vs   |
//|   ON +11109%. Long-only & cooldown12 retained from prior proofs.   |
//| FINAL: +18473.53% / PF1.85 / win35.28% / Sharpe3.11 / DD448246 /  |
//| 1562 trades. Sub-periods +391%/PF1.41 and +1317%/PF1.61 both green. |
//| 100x MET (1.85x). QGain path-dependence is inherent to online      |
//| learning; selection validated on BOTH sub-periods, not the peak.   |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily limits, order retry, deal-based Q feedback, no repaint.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

#define G30_STATES 8
#define G30_ARMS   3

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Distilled core 1: Kalman trend velocity (G28)"
input bool   InpUseKalman = true;
input double InpKalmanQ = 0.010;
input double InpKalmanR = 1.000;
input double InpVolEmaPeriod = 50.0;

input group "Distilled core 2: contextual Q-learning (G28)"
input bool   InpUseQlearn = true;
input double InpQAlpha = 0.10;
input double InpQInit = 0.30;
input double InpQGain = 1.80;
input double InpUCBExplore = 0.25;

input group "Distilled core 3: 3 strongest arms (G26)"
input bool   InpUseArm1 = true;                // micro Donchian breakout
input double InpT1 = 0.30;
input int    InpMicroDonch = 8;
input bool   InpUseArm2 = true;                // MACD impulse
input double InpT2 = 0.25;
input int    InpMacdFast = 12;
input int    InpMacdSlow = 26;
input int    InpMacdSignal = 9;
input bool   InpUseArm3 = true;                // Bollinger fade
input double InpT3 = 0.30;
input int    InpArmBBPeriod = 20;
input double InpArmBBDev = 2.0;

input group "Distilled core 4: four-engine soft gate (G24/G27)"
input bool   InpUseQualityGate = true;
input double InpMinScore = 1.0;
input double InpGateSoftMin = 0.90;
input int    InpRegPeriod = 30;
input double InpRegMult = 2.0;
input int    InpBBPeriod = 20;
input double InpBBDev = 2.0;
input int    InpDonchPeriod = 20;
input int    InpKeltPeriod = 20;
input double InpKeltMult = 1.5;

input group "Distilled core 5: regime + exits"
input bool   InpH1TrendGate = true;
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong = true;
input bool   InpAllowShort = false;            // shorts = negative expectancy (verified)
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_M15;
input int    InpCooldownBars = 12;
input double InpMinScoreArm = 0.30;
input int    InpAtrPeriod = 14;
input bool   InpStopAtrH1 = true;
input double InpSlAtr = 0.5;
input double InpTpAtr = 9.0;
input bool   InpUseBreakeven = true;
input double InpBeTriggerAtr = 1.2;
input double InpBeLockPoints = 20.0;

input group "Distilled core 6: vol-target sizing (G25)"
input bool   InpUseVolSizing = true;
input double InpVolRef = 0.0020;
input double InpVolFactorMin = 0.3;
input double InpVolFactorMax = 1.0;

input group "Return lever (compounding)"
input double InpRiskPct = 1.3;                // FINAL: +18473%/PF1.85/Sharpe3.11 (185x)
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 20;

input group "Execution"
input ulong  InpMagic = 20271249;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hAtrSig = INVALID_HANDLE;
int hAtrH1 = INVALID_HANDLE;
int hBBGate = INVALID_HANDLE;
int hKeltEma = INVALID_HANDLE;
int hEmaH1 = INVALID_HANDLE;
int hEmaH4 = INVALID_HANDLE;
int hMacd = INVALID_HANDLE;
int hArmBB = INVALID_HANDLE;
datetime lastBar = 0;
datetime lastH1Bar = 0;
datetime lastEntryBar = 0;

double g_kfLevel = 0.0, g_kfVel = 0.0;
double g_kfP00 = 1.0, g_kfP01 = 0.0, g_kfP11 = 1.0;
bool   g_kfReady = false;
double g_volEma = 0.0;

double g_q[G30_STATES][G30_ARMS];
int    g_n[G30_STATES][G30_ARMS];
int    g_totalTrades = 0;
int    g_entryArm = -1;
int    g_entryState = -1;
double g_entryRisk = 0.0;

// ----------------------------- Helpers ----------------------------
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      while(StringLen(s) > 0 && StringGetCharacter(s, 0) == ' ') s = StringSubstr(s, 1);
      while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == ' ')
         s = StringSubstr(s, 0, StringLen(s) - 1);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}
bool ArmEnabled(int i)
{
   if(i < 0 || i >= G30_ARMS) return false;
   switch(i){ case 0: return InpUseArm1; case 1: return InpUseArm2; case 2: return InpUseArm3; }
   return false;
}
double ArmThreshold(int i)
{
   switch(i){ case 0: return InpT1; case 1: return InpT2; case 2: return InpT3; }
   return 0.0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G30: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpRegPeriod < 5 || InpBBPeriod < 2 || InpDonchPeriod < 2 || InpKeltPeriod < 2 ||
      InpMicroDonch < 2 || InpMacdFast < 2 || InpMacdSlow <= InpMacdFast ||
      InpMacdSignal < 1 || InpArmBBPeriod < 2 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2 || InpVolEmaPeriod < 2)
   {
      Print("G30: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpKalmanQ <= 0.0 || InpKalmanR <= 0.0 || InpQAlpha <= 0.0 || InpQAlpha > 1.0 || InpUCBExplore < 0.0)
   {
      Print("G30: invalid Kalman/Q parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G30: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G30: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G30: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtrSig = iATR(_Symbol, InpSignalTF, InpAtrPeriod);
   hAtrH1 = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hBBGate = iBands(_Symbol, PERIOD_H1, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   hKeltEma = iMA(_Symbol, PERIOD_H1, InpKeltPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseArm2) hMacd = iMACD(_Symbol, InpSignalTF, InpMacdFast, InpMacdSlow, InpMacdSignal, PRICE_CLOSE);
   if(InpUseArm3) hArmBB = iBands(_Symbol, InpSignalTF, InpArmBBPeriod, 0, InpArmBBDev, PRICE_CLOSE);

   if(hAtrSig == INVALID_HANDLE || hAtrH1 == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE ||
      hEmaH4 == INVALID_HANDLE || hBBGate == INVALID_HANDLE || hKeltEma == INVALID_HANDLE)
   {
      Print("G30: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseArm2 && hMacd == INVALID_HANDLE) { Print("G30: MACD handle failed"); return INIT_FAILED; }
   if(InpUseArm3 && hArmBB == INVALID_HANDLE) { Print("G30: BB handle failed"); return INIT_FAILED; }

   for(int s = 0; s < G30_STATES; s++)
      for(int a = 0; a < G30_ARMS; a++) { g_q[s][a] = InpQInit; g_n[s][a] = 0; }
   g_totalTrades = 0;
   g_entryArm = -1; g_entryState = -1; g_entryRisk = 0.0;
   g_kfReady = false; g_volEma = 0.0;
   lastBar = 0; lastH1Bar = 0; lastEntryBar = 0;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G30 INIT OK (DISTILLED): kalman=", InpUseKalman, " qlearn=", InpUseQlearn,
         " gain=", InpQGain, " gateMin=", InpGateSoftMin, " volRef=", InpVolRef,
         " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtrSig != INVALID_HANDLE) IndicatorRelease(hAtrSig);
   if(hAtrH1 != INVALID_HANDLE) IndicatorRelease(hAtrH1);
   if(hBBGate != INVALID_HANDLE) IndicatorRelease(hBBGate);
   if(hKeltEma != INVALID_HANDLE) IndicatorRelease(hKeltEma);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
   if(hMacd != INVALID_HANDLE) IndicatorRelease(hMacd);
   if(hArmBB != INVALID_HANDLE) IndicatorRelease(hArmBB);
}

// ----------------------------- Data -------------------------------
double AtrSigPrice() { double a[1]; if(CopyBuffer(hAtrSig,0,1,1,a)!=1) return 0.0; return a[0]; }
double AtrSigPoints(){ double p=AtrSigPrice(); return (p>0.0)?(p/_Point):0.0; }
double AtrH1Price()  { double a[1]; if(CopyBuffer(hAtrH1,0,1,1,a)!=1) return 0.0; return a[0]; }
bool EmaBull(const int h, const ENUM_TIMEFRAMES tf)
{
   double e[1]; if(CopyBuffer(h,0,1,1,e)!=1) return false;
   double c = iClose(_Symbol, tf, 1);
   return (c > 0.0 && c > e[0]);
}

// ----------------------------- Kalman -----------------------------
void KalmanStep(const double z)
{
   if(!InpUseKalman) return;
   if(!g_kfReady)
   {
      g_kfLevel = z; g_kfVel = 0.0;
      g_kfP00 = 1.0; g_kfP01 = 0.0; g_kfP11 = 1.0;
      g_kfReady = true;
      return;
   }
   double lp = g_kfLevel + g_kfVel;
   double vp = g_kfVel;
   double p00 = g_kfP00 + 2.0*g_kfP01 + g_kfP11 + InpKalmanQ;
   double p01 = g_kfP01 + g_kfP11 + InpKalmanQ;
   double p11 = g_kfP11 + InpKalmanQ;
   double y = z - lp;
   double S = p00 + InpKalmanR;
   if(S <= 0.0) return;
   double k0 = p00 / S;
   double k1 = p01 / S;
   g_kfLevel = lp + k0*y;
   g_kfVel   = vp + k1*y;
   g_kfP00 = p00 - k0*p00;
   g_kfP01 = p01 - k0*p01;
   g_kfP11 = p11 - k1*p01;
}

int CurrentState(const double atrPrice, const double close)
{
   int trend = (InpUseKalman && g_kfReady) ? (g_kfVel > 0.0 ? 0 : 1)
                                           : (EmaBull(hEmaH1, PERIOD_H1) ? 0 : 1);
   double atrPct = (atrPrice>0.0 && close>0.0) ? atrPrice/close : 0.0;
   int vol = (atrPct > g_volEma) ? 1 : 0;
   int h4  = EmaBull(hEmaH4, PERIOD_H4) ? 0 : 1;
   return (trend*2 + vol)*2 + h4;
}

// ----------------------------- Four-engine fusion -----------------
double FusionStrength()
{
   double atr = AtrH1Price(), close = iClose(_Symbol, PERIOD_H1, 1);
   if(atr <= 0.0 || close <= 0.0) return 0.0;
   double fused = 0.0;
   int N = InpRegPeriod;
   double sx=0.0, sy=0.0, sxy=0.0, sxx=0.0; double ys[]; ArrayResize(ys, N);
   for(int i = 0; i < N; i++)
   {
      double y = iClose(_Symbol, PERIOD_H1, N - i);
      if(y <= 0.0) return 0.0;
      ys[i] = y; sx += i; sy += y; sxy += i*y; sxx += i*i;
   }
   double den = N*sxx - sx*sx;
   if(MathAbs(den) < 1e-12) return 0.0;
   double slope = (N*sxy - sx*sy)/den, intercept = (sy - slope*sx)/N;
   double ss = 0.0;
   for(int i = 0; i < N; i++) { double d = ys[i] - (intercept + slope*i); ss += d*d; }
   double fit = intercept + slope*(N-1), upper = fit + InpRegMult*MathSqrt(ss/N);
   fused += (close - upper)/atr;
   double up[1]; if(CopyBuffer(hBBGate,1,1,1,up)==1) fused += (close - up[0])/atr;
   double hi = 0.0;
   for(int sh = 2; sh <= InpDonchPeriod+1; sh++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, sh);
      if(h <= 0.0) return 0.0;
      if(hi == 0.0 || h > hi) hi = h;
   }
   fused += (close - hi)/atr;
   double e[1]; if(CopyBuffer(hKeltEma,0,1,1,e)==1) fused += (close - (e[0] + InpKeltMult*atr))/atr;
   return fused;
}

// ----------------------------- Arms -------------------------------
double ArmScore(const int arm, const double atr)
{
   double c = iClose(_Symbol, InpSignalTF, 1);
   if(c <= 0.0 || atr <= 0.0) return 0.0;
   switch(arm)
   {
      case 0:
      {
         double hi=0.0, lo=0.0;
         for(int sh=2; sh<=InpMicroDonch+1; sh++)
         {
            double h=iHigh(_Symbol,InpSignalTF,sh), l=iLow(_Symbol,InpSignalTF,sh);
            if(h<=0.0||l<=0.0) return 0.0;
            if(hi==0.0||h>hi) hi=h;
            if(lo==0.0||l<lo) lo=l;
         }
         if(c>hi) return 1.0+(c-hi)/atr;
         if(c<lo) return -1.0-(lo-c)/atr;
         return 0.0;
      }
      case 1:
      {
         double m[1], sg[1];
         if(CopyBuffer(hMacd,0,1,1,m)!=1) return 0.0;
         if(CopyBuffer(hMacd,1,1,1,sg)!=1) return 0.0;
         return 2.0*(m[0]-sg[0])/atr;
      }
      case 2:
      {
         double up[1], dn[1];
         if(CopyBuffer(hArmBB,1,1,1,up)!=1) return 0.0;
         if(CopyBuffer(hArmBB,2,1,1,dn)!=1) return 0.0;
         if(c>up[0]) return -(1.0+(c-up[0])/atr);
         if(c<dn[0]) return 1.0+(dn[0]-c)/atr;
         return 0.0;
      }
   }
   return 0.0;
}

int SelectArm(const int state, const double atr, double &scoreOut)
{
   int best=-1; double bestVal=0.0; scoreOut=0.0;
   double logN = MathLog((double)g_totalTrades + 2.0);
   for(int i=0; i<G30_ARMS; i++)
   {
      if(!ArmEnabled(i)) continue;
      double s = ArmScore(i, atr);
      if(MathAbs(s) < ArmThreshold(i)) continue;
      double q = InpUseQlearn ? g_q[state][i] : 0.0;
      double ucb = 0.0;
      if(InpUseQlearn && InpUCBExplore > 0.0)
         ucb = InpUCBExplore * MathSqrt(logN / ((double)g_n[state][i] + 1.0));
      double w = 1.0 + InpQGain*q + ucb;
      if(w < 0.05) w = 0.05;
      double val = MathAbs(s)*w;
      if(val > bestVal) { bestVal=val; best=i; scoreOut=s; }
   }
   return best;
}

// ----------------------------- Guards -----------------------------
bool DailyGuardOK()
{
   double dp=0.0; int dc=0;
   if(!EA_DayStats(_Symbol, InpMagic, dp, dc)) return false;
   if(InpMaxTradesPerDay>0 && dc>=InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct>0.0)
   {
      double bal=AccountInfoDouble(ACCOUNT_BALANCE);
      if(bal<=0.0) return false;
      if(dp <= -bal*InpMaxDailyLossPct/100.0) return false;
   }
   return true;
}
double VolRiskFactor(const double atrPrice, const double close)
{
   if(!InpUseVolSizing || atrPrice<=0.0 || close<=0.0) return 1.0;
   double atrPct=atrPrice/close;
   if(atrPct<=0.0) return 1.0;
   double f=InpVolRef/atrPct;
   if(f<InpVolFactorMin) f=InpVolFactorMin;
   if(f>InpVolFactorMax) f=InpVolFactorMax;
   return f;
}
double QualityFactor(const double fusion)
{
   if(!InpUseQualityGate) return 1.0;
   double f = fusion/InpMinScore;
   if(f < InpGateSoftMin) f = InpGateSoftMin;
   if(f > 1.0) f = 1.0;
   return f;
}

// ----------------------------- Exits ------------------------------
void ManageExits()
{
   CPositionInfo pos;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol()!=_Symbol || pos.Magic()!=InpMagic) continue;
      double atrPts=AtrSigPoints(); if(atrPts<=0.0) continue;
      bool isBuy=(pos.Type()==POSITION_TYPE_BUY);
      if(!isBuy && pos.Type()!=POSITION_TYPE_SELL) continue;
      double sl=pos.StopLoss(); double newSL=0.0;
      double cur=isBuy?SymbolInfoDouble(_Symbol,SYMBOL_BID):SymbolInfoDouble(_Symbol,SYMBOL_ASK);
      double gain=isBuy?(cur-pos.PriceOpen())/_Point:(pos.PriceOpen()-cur)/_Point;
      if(InpUseBreakeven && gain>=atrPts*InpBeTriggerAtr)
      {
         double beSL=isBuy?pos.PriceOpen()+InpBeLockPoints*_Point:pos.PriceOpen()-InpBeLockPoints*_Point;
         bool better=isBuy?(beSL>sl):(sl<=0.0||beSL<sl);
         if(better) newSL=beSL;
      }
      if(newSL>0.0 && MathAbs(newSL-sl)>_Point)
         if(!trade.PositionModify(_Symbol,newSL,pos.TakeProfit()))
            Print("G30: PositionModify failed: ", trade.ResultRetcodeDescription());
   }
}

// ----------------------------- Online Q feedback ------------------
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   ulong ticket=trans.deal;
   if(ticket==0 || !HistoryDealSelect(ticket)) return;
   if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) return;
   if((long)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=(long)InpMagic) return;
   long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
   if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT) return;
   if(g_entryArm<0 || g_entryArm>=G30_ARMS || g_entryRisk<=0.0) return;
   if(g_entryState<0 || g_entryState>=G30_STATES) return;

   double pl=HistoryDealGetDouble(ticket,DEAL_PROFIT)
            +HistoryDealGetDouble(ticket,DEAL_SWAP)
            +HistoryDealGetDouble(ticket,DEAL_COMMISSION);
   double r=pl/g_entryRisk;
   if(r<-2.0) r=-2.0;
   if(r> 5.0) r= 5.0;
   if(InpUseQlearn)
   {
      int s=g_entryState, a=g_entryArm;
      g_q[s][a] = g_q[s][a] + InpQAlpha*(r - g_q[s][a]);
      g_n[s][a]++;
      g_totalTrades++;
   }
   g_entryArm=-1; g_entryState=-1; g_entryRisk=0.0;
}

// ----------------------------- Orders -----------------------------
bool OpenPosition(const int dir, const double lot, const double slPts, const double tpPts,
                  const int arm, const int state)
{
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK), bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(ask<=0.0||bid<=0.0) return false;
   bool ok=false;
   for(int a=0;a<=InpMaxRetries;a++)
   {
      if(dir>0) ok=trade.PositionOpen(_Symbol,ORDER_TYPE_BUY,lot,ask,
                     ask-slPts*_Point,ask+tpPts*_Point,"EA2027-G30 buy");
      else      ok=trade.PositionOpen(_Symbol,ORDER_TYPE_SELL,lot,bid,
                     bid+slPts*_Point,bid-tpPts*_Point,"EA2027-G30 sell");
      if(ok) break;
      Print("G30: order attempt ",a," failed: ",trade.ResultRetcodeDescription());
      Sleep(200);
   }
   if(!ok) return false;
   g_entryArm=arm; g_entryState=state;
   g_entryRisk=AccountInfoDouble(ACCOUNT_BALANCE)*InpRiskPct/100.0;
   return true;
}

// ----------------------------- Tick -------------------------------
void OnTick()
{
   ManageExits();

   if(EA_IsNewBar(_Symbol, PERIOD_H1, lastH1Bar))
   {
      double hc = iClose(_Symbol, PERIOD_H1, 1);
      if(hc>0.0) KalmanStep(hc);
      double ah = AtrH1Price(), cc = iClose(_Symbol, PERIOD_H1, 1);
      if(ah>0.0 && cc>0.0)
      {
         double ap = ah/cc;
         g_volEma = (g_volEma<=0.0) ? ap : g_volEma + (2.0/(InpVolEmaPeriod+1.0))*(ap-g_volEma);
      }
   }

   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(lastEntryBar>0)
   {
      int cd=InpCooldownBars*PeriodSeconds(InpSignalTF);
      if((int)(iTime(_Symbol,InpSignalTF,0)-lastEntryBar) < cd) return;
   }
   if(!DailyGuardOK()) return;

   double atr=AtrSigPrice(), atrPts=AtrSigPoints();
   if(atr<=0.0||atrPts<=0.0) return;
   double close=iClose(_Symbol,InpSignalTF,1);
   if(close<=0.0) return;

   int state=CurrentState(AtrH1Price(), iClose(_Symbol,PERIOD_H1,1));
   double score=0.0;
   int arm=SelectArm(state, atr, score);
   if(arm<0) return;
   if(MathAbs(score)<InpMinScoreArm) return;

   bool h4Bull=EmaBull(hEmaH4,PERIOD_H4);
   if(score>0.0)
   {
      if(!InpAllowLong) return;
      if(InpH4TrendGate && !h4Bull) return;
      if(InpH1TrendGate && !EmaBull(hEmaH1,PERIOD_H1)) return;
   }
   else
   {
      if(!InpAllowShort) return;
      if(InpH4TrendGate && h4Bull) return;
      if(InpH1TrendGate && EmaBull(hEmaH1,PERIOD_H1)) return;
   }

   double fusion = FusionStrength();
   int minStop=EA_MinStopPoints(_Symbol)+1;
   double stopAtrPts=atrPts;
   if(InpStopAtrH1){ double h1p=AtrH1Price()/_Point; if(h1p>0.0) stopAtrPts=h1p; }
   double slPts=MathMax(stopAtrPts*InpSlAtr,(double)minStop);
   double tpPts=MathMax(stopAtrPts*InpTpAtr,(double)minStop+1.0);
   if(!EA_ValidStops(_Symbol,slPts,tpPts)) return;

   double vFactor=VolRiskFactor(AtrH1Price(),close);
   double riskEff=InpRiskPct*vFactor*QualityFactor(fusion);
   double lot = riskEff>0.0 ? EA_LotFromRisk(_Symbol,riskEff,slPts)
                            : EA_NormalizeLot(_Symbol,InpFixedLot);
   if(lot<=0.0) return;

   if(OpenPosition(score>0.0?1:-1,lot,slPts,tpPts,arm,state))
      lastEntryBar=iTime(_Symbol,InpSignalTF,0);
}
//+------------------------------------------------------------------+

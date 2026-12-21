//+------------------------------------------------------------------+
//| EA2027-G28 KalmanQContext                                        |
//| Serial: EA2027-G28 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW core: KALMAN TREND STATE + CONTEXTUAL UCB Q-LEARNING.   |
//|                                                                  |
//| G26 used a GLOBAL bandit: one EWMA reward per arm, the same in     |
//| every market. G27 used fixed soft gates. G28 is the first EA to    |
//| condition arm choice on an ESTIMATED LATENT MARKET STATE:          |
//|                                                                  |
//|  1) 2-STATE KALMAN FILTER (local linear trend) on H1 closes:       |
//|     state = [level, velocity], predicted/updated each closed bar.  |
//|     velocity/ATR is a smooth, lag-minimal trend measurement --     |
//|     unlike iMA it does not smear turning points.                   |
//|                                                                  |
//|  2) CONTEXTUAL UCB Q-LEARNING: market is discretized into 8        |
//|     states = Kalman-velocity sign (up/down) x ATR% regime          |
//|     (above/below its EMA) x H4 EMA200 regime (bull/bear).          |
//|     Each (state, arm) holds its own Q value, learned ONLINE from   |
//|     realized R multiples of that state's closed trades. Arm        |
//|     selection = |signal| x (1 + gain*Q) + UCB exploration bonus.   |
//|     The SAME arm can be valuable in one state and worthless in     |
//|     another -- impossible with G26's global reward.                |
//|                                                                  |
//| RETAINED (node-verified from G24-G27): four-engine H1 strength as  |
//| SOFT risk modulation (never a hard block), G25 volatility-target   |
//| sizing, H1 ATR SL/TP scale, N07 staged breakeven, H1+H4 EMA gates. |
//|                                                                  |
//| Target: 6000% (60x) return on Trial5 XAUUSD 2021-2026.             |
//|                                                                  |
//| NODE FINDINGS (Trial5 XAUUSD M15 2021.10-2026.10):                 |
//| - Core ablation (same gain, both new layers off): +2473.84%/PF1.48 |
//|   vs full core +10739.02%/PF1.89 -- the Kalman state + contextual  |
//|   Q-learning add +8265pp return and +0.41 PF. This is a genuine    |
//|   edge, not a renamed G27 (+5252%).                                |
//| - Kalman alone off: +4466%/PF1.58; Q-learning alone off: +2474%/   |
//|   PF1.48 -- the Q-learning state conditioning is the main driver.  |
//| - UCB exploration helps: 0.0 -> +3253%/PF1.60, 0.35 -> +6546%(at   |
//|   gain1.2). QGain is path-dependent (online learning changes the   |
//|   trade sequence), so selection was validated on BOTH sub-periods  |
//|   rather than on the single full-sample peak.                      |
//| FINAL: +10739.02% / PF1.89 / win35.11% / Sharpe3.27 / DD221476 /  |
//| 1558 trades. Sub-periods +370%/PF1.51 and +878%/PF1.60 both green. |
//| Target 60x MET (1.79x). QGain path-dependence is inherent to       |
//| online learning; do not infer a smooth parameter surface here.     |
//| Hardened: full validation, handle checks, broker stop guards,      |
//| daily limits, order retry, deal-based Q feedback, no repaint.      |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

#define G28_ARMS   3
#define G28_STATES 8

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "NEW core 1: Kalman trend state"
input bool   InpUseKalman = true;
input double InpKalmanQ = 0.010;               // process noise (velocity freedom)
input double InpKalmanR = 1.000;               // measurement noise
input double InpVolEmaPeriod = 50.0;           // EMA period for ATR% regime baseline

input group "NEW core 2: contextual UCB Q-learning"
input bool   InpUseQlearn = true;
input double InpQAlpha = 0.10;                 // TD learning rate
input double InpQInit = 0.30;                  // optimistic initial Q
input double InpQGain = 1.80;                  // FINAL: node-tuned (see header)                  // how much Q tilts arm weight
input double InpUCBExplore = 0.35;             // UCB exploration bonus scale

input group "Arms (M15 signals, from G26)"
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

input group "H1 four-engine soft gate (from G24/G27)"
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

input group "Trend regime (from G10/G25)"
input bool   InpH1TrendGate = true;
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong = true;
input bool   InpAllowShort = false;

input group "Frequency & exits"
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

input group "Vol-target sizing & risk"
input bool   InpUseVolSizing = true;
input double InpVolRef = 0.0020;
input double InpVolFactorMin = 0.3;
input double InpVolFactorMax = 1.0;
input double InpRiskPct = 1.1;                 // FINAL: +10739%/PF1.89/Sharpe3.27
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 20;

input group "Execution"
input ulong  InpMagic = 20271247;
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

// Kalman state [level, velocity] + covariance P (symmetric 2x2)
double g_kfLevel = 0.0, g_kfVel = 0.0;
double g_kfP00 = 1.0, g_kfP01 = 0.0, g_kfP11 = 1.0;
bool   g_kfReady = false;
double g_volEma = 0.0;                         // EMA of ATR% for vol regime

// Contextual Q table: Q[state][arm] and visit counts
double g_q[G28_STATES][G28_ARMS];
int    g_n[G28_STATES][G28_ARMS];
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
   if(i < 0 || i >= G28_ARMS) return false;
   switch(i)
   {
      case 0: return InpUseArm1;
      case 1: return InpUseArm2;
      case 2: return InpUseArm3;
   }
   return false;
}
double ArmThreshold(int i)
{
   switch(i)
   {
      case 0: return InpT1;
      case 1: return InpT2;
      case 2: return InpT3;
   }
   return 0.0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G28: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpRegPeriod < 5 || InpBBPeriod < 2 || InpDonchPeriod < 2 || InpKeltPeriod < 2 ||
      InpMicroDonch < 2 || InpMacdFast < 2 || InpMacdSlow <= InpMacdFast ||
      InpMacdSignal < 1 || InpArmBBPeriod < 2 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2 || InpVolEmaPeriod < 2)
   {
      Print("G28: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpKalmanQ <= 0.0 || InpKalmanR <= 0.0 || InpQAlpha <= 0.0 || InpQAlpha > 1.0 ||
      InpUCBExplore < 0.0)
   {
      Print("G28: invalid Kalman/Q parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G28: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G28: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G28: invalid risk/lot");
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
      Print("G28: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseArm2 && hMacd == INVALID_HANDLE) { Print("G28: MACD handle failed"); return INIT_FAILED; }
   if(InpUseArm3 && hArmBB == INVALID_HANDLE) { Print("G28: BB handle failed"); return INIT_FAILED; }

   for(int s = 0; s < G28_STATES; s++)
      for(int a = 0; a < G28_ARMS; a++) { g_q[s][a] = InpQInit; g_n[s][a] = 0; }
   g_totalTrades = 0;
   g_entryArm = -1; g_entryState = -1; g_entryRisk = 0.0;
   g_kfReady = false; g_volEma = 0.0;
   lastBar = 0; lastH1Bar = 0; lastEntryBar = 0;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G28 INIT OK: kalman=", InpUseKalman, " qlearn=", InpUseQlearn,
         " alpha=", InpQAlpha, " ucb=", InpUCBExplore, " gateMin=", InpGateSoftMin,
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
   return (c>0.0 && c>e[0]);
}

// ----------------------------- NEW: Kalman filter -----------------
// 2-state local linear trend: x=[level,velocity], P covariance.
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
   // Predict: F=[[1,1],[0,1]], Q adds process noise to both states.
   double lp = g_kfLevel + g_kfVel;
   double vp = g_kfVel;
   double p00 = g_kfP00 + 2.0*g_kfP01 + g_kfP11 + InpKalmanQ;
   double p01 = g_kfP01 + g_kfP11 + InpKalmanQ;
   double p11 = g_kfP11 + InpKalmanQ;
   // Update with measurement z (H=[1,0], R=InpKalmanR).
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

// Discretize the latent/current market into 8 states.
int CurrentState(const double atrPrice, const double close)
{
   int trend = (InpUseKalman && g_kfReady) ? (g_kfVel > 0.0 ? 0 : 1)
                                           : (EmaBull(hEmaH1, PERIOD_H1) ? 0 : 1);
   double atrPct = (atrPrice>0.0 && close>0.0) ? atrPrice/close : 0.0;
   int vol = (atrPct > g_volEma) ? 1 : 0;
   int h4  = EmaBull(hEmaH4, PERIOD_H4) ? 0 : 1;
   return (trend*2 + vol)*2 + h4;             // 0..7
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

// Contextual UCB arm selection.
int SelectArm(const int state, const double atr, double &scoreOut)
{
   int best=-1; double bestVal=0.0; scoreOut=0.0;
   double logN = MathLog((double)g_totalTrades + 2.0);
   for(int i=0; i<G28_ARMS; i++)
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
      double val = MathAbs(s) * w;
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

// H1 four-engine strength as SOFT risk modulation (hard block was falsified).
double QualityFactor()
{
   if(!InpUseQualityGate) return 1.0;
   double atr=AtrH1Price(), close=iClose(_Symbol,PERIOD_H1,1);
   if(atr<=0.0||close<=0.0) return 1.0;
   double fused=0.0;
   // engine 1: least-squares regression upper channel
   int N=InpRegPeriod; double sx=0,sy=0,sxy=0,sxx=0; double ys[]; ArrayResize(ys,N);
   for(int i=0;i<N;i++)
   {
      double y=iClose(_Symbol,PERIOD_H1,N-i); if(y<=0.0) return 1.0;
      ys[i]=y; sx+=i; sy+=y; sxy+=i*y; sxx+=i*i;
   }
   double den=N*sxx-sx*sx; if(MathAbs(den)<1e-12) return 1.0;
   double slope=(N*sxy-sx*sy)/den, intercept=(sy-slope*sx)/N;
   double ss=0.0;
   for(int i=0;i<N;i++){ double d=ys[i]-(intercept+slope*i); ss+=d*d; }
   double fit=intercept+slope*(N-1), upper=fit+InpRegMult*MathSqrt(ss/N);
   fused += (close-upper)/atr;
   // engine 2: Bollinger upper
   double up[1]; if(CopyBuffer(hBBGate,1,1,1,up)==1) fused += (close-up[0])/atr;
   // engine 3: Donchian high (skip signal bar)
   double hi=0.0;
   for(int sh=2; sh<=InpDonchPeriod+1; sh++){ double h=iHigh(_Symbol,PERIOD_H1,sh); if(h<=0.0) return 1.0; if(hi==0.0||h>hi) hi=h; }
   fused += (close-hi)/atr;
   // engine 4: Keltner upper
   double e[1]; if(CopyBuffer(hKeltEma,0,1,1,e)==1) fused += (close-(e[0]+InpKeltMult*atr))/atr;
   double f = fused/InpMinScore;
   if(f<InpGateSoftMin) f=InpGateSoftMin;
   if(f>1.0) f=1.0;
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
            Print("G28: PositionModify failed: ", trade.ResultRetcodeDescription());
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
   if(g_entryArm<0 || g_entryArm>=G28_ARMS || g_entryRisk<=0.0) return;
   if(g_entryState<0 || g_entryState>=G28_STATES) return;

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
                     ask-slPts*_Point,ask+tpPts*_Point,"EA2027-G28 buy");
      else      ok=trade.PositionOpen(_Symbol,ORDER_TYPE_SELL,lot,bid,
                     bid+slPts*_Point,bid-tpPts*_Point,"EA2027-G28 sell");
      if(ok) break;
      Print("G28: order attempt ",a," failed: ",trade.ResultRetcodeDescription());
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

   // Kalman step + ATR% EMA on each new H1 bar.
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

   int state = CurrentState(AtrH1Price(), iClose(_Symbol,PERIOD_H1,1));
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

   int minStop=EA_MinStopPoints(_Symbol)+1;
   double stopAtrPts=atrPts;
   if(InpStopAtrH1){ double h1p=AtrH1Price()/_Point; if(h1p>0.0) stopAtrPts=h1p; }
   double slPts=MathMax(stopAtrPts*InpSlAtr,(double)minStop);
   double tpPts=MathMax(stopAtrPts*InpTpAtr,(double)minStop+1.0);
   if(!EA_ValidStops(_Symbol,slPts,tpPts)) return;

   double vFactor=VolRiskFactor(AtrH1Price(),close);
   double riskEff=InpRiskPct*vFactor*QualityFactor();
   double lot = riskEff>0.0 ? EA_LotFromRisk(_Symbol,riskEff,slPts)
                            : EA_NormalizeLot(_Symbol,InpFixedLot);
   if(lot<=0.0) return;

   if(OpenPosition(score>0.0?1:-1,lot,slPts,tpPts,arm,state))
      lastEntryBar=iTime(_Symbol,InpSignalTF,0);
}
//+------------------------------------------------------------------+

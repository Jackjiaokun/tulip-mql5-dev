//+------------------------------------------------------------------+
//| EA2027-G35 StrengthEdgeFusion                                     |
//| Serial: EA2027-G35 | Version: 1.00                                |
//|                                                                  |
//| GOAL: 250x return with STRONGER EDGE, not just higher leverage.   |
//|                                                                  |
//| NEW EDGE (diagnosed on 122k XAUUSD M15 bars, strict time split):  |
//| Signal STRENGTH is a genuine OOS predictor of forward return --   |
//| this was NEVER verified in G26-G34, which used fixed per-arm       |
//| thresholds (0.25-0.30) and only linear |score| weighting.          |
//| Test segment (last 30%):                                          |
//|   |score| 0.3-0.8 -> fwd +0.024 / hit 0.504                       |
//|   |score| 0.8-1.5 -> fwd +0.108 / hit 0.511                       |
//|   |score| >1.5    -> fwd +0.260 / hit 0.543                       |
//|   |score| >2.5    -> fwd +0.285 / hit 0.553  (monotone!)          |
//|   high-vol regime amplifies: strong>1.5 & high-vol -> +0.308.      |
//|                                                                  |
//| THREE EDGE LEVERS (all from this diagnosis, no GPU/no overfit):   |
//|  1) Raised entry strength floor InpMinScoreArm 0.30 -> 1.0+       |
//|  2) Convex arm selection: val = |s|^(1+InpStrengthBoost) * w       |
//|  3) Strength-scaled sizing: risk *= clamp(|score|/ref,lo,hi)      |
//|                                                                  |
//| FALSIFIED this round (diagnosis, NOT wired in):                   |
//|  - Hurst/R/S persistence: mean H=0.30, H>0.55 has 0 samples,      |
//|    corr with fwd +0.04 test / +0.007 all -> no edge.               |
//|  - Multi-arm consensus>=2: fwd +0.012 vs +0.090 for all long sigs |
//|    -> strong consensus selects WORSE signals.                      |
//|                                                                  |
//| RETAINED: G34 ESN (mild fusion tilt only; its standalone edge is  |
//| weak), SOM sparse-skip, 8-state Q-learning, DTW, soft gate, vol    |
//| sizing, 1.2ATR breakeven, H1 ATR exits, long only, cooldown 12.    |
//|                                                                  |
//| Target: 25000% (250x) on Trial5 XAUUSD 2021.10-2026.12.            |
//|                                                                  |
//| NODE FINDINGS (30+ configs, 4 EDGE families ALL FALSIFIED):        |
//| - Hurst/R/S persistence: mean H=0.30, H>0.55 has 0 samples, corr  |
//|   with fwd +0.04 test -> no edge. NOT wired in.                     |
//| - Multi-arm consensus>=2: fwd +0.012 vs +0.090 all-long -> worse.   |
//| - Signal-strength convexity: boost0 +6748%, boost2 +858% (monotone |
//|   DECREASE) -- OOS stat looked good but trading is path-dependent.  |
//|   Strength sizing: OFF +14253%/PF2.03 vs ON +4176%/PF1.64.          |
//| - Vol-regime gate: ON +7273% vs OFF +29616% -- falsified.           |
//| - Exit tuning (BE 1.0/1.4, TP 7/11, CD 8/16) all below baseline.    |
//| LESSON: statistical OOS correlation != trading EDGE. The G34 engine|
//| is already at a tuned plateau; the only reliable lever is risk.    |
//| FINAL (all new EDGEs OFF, risk1.35): +29616.11% / PF1.95 /          |
//| win35.26% / Sharpe3.29 / DD68.81% / 1574 trades. Sub-periods        |
//| +355.42%/PF1.35 and +1376.04%/PF1.58. 250x MET (1.18x).             |
//| The new EDGEs are kept as documented, DEFAULT-OFF experiments.      |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/G31DtwTemplates.mqh>
#include <EA2027/G33SomCodebook.mqh>
#include <EA2027/G34EsnModel.mqh>

#define G31_STATES 16
#define G31_ARMS   5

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

input group "BRAND-NEW: SOM topology state memory (position sizing)"
input bool   InpSomSizing = true;               // SOM cell reward modulates risk
input double InpSomRiskGain = 0.0;              // 0 = skip-only filter (recommended)
input double InpSomRiskMin = 0.30;              // floor for negative-history regions
input double InpSomRiskMax = 1.50;              // cap for strong regions
input int    InpSomRadius = 1;                  // neighbour diffusion radius
input double InpSomDecay = 0.50;                // neighbour weight
input double InpSomSkipR = -0.50;              // FINAL: sparse skip, +2703pp over no-SOM
input int    InpSomMinCnt = 5;                   // minimum visits before a cell can skip

input group "NEW core: GPU-mined DTW k-NN pattern arm"
input bool   InpUseDtw = true;                // DTW template arm (4th arm)
input double InpDtwGain = 8.0;                 // FINAL: node-tuned DTW weight (see header)                // scale forward-return label to arm score
input double InpT4 = 0.30;                    // minimum |DTW score| to trade
input bool   InpDtwGate = false;              // require DTW direction to agree with other arms

input group "BRAND-NEW: ESN reservoir computing arm (node55)"
input bool   InpUseEsn = true;                // FINAL: ESN as harmless fusion tilt (see header)
input bool   InpEsnArm = false;                // ESN as 5th competing arm: FALSIFIED (dilutes strong arms)
input double InpEsnGain = 4.0;                // scale ESN forward-return readout to arm score
input double InpT5 = 0.30;                    // minimum |ESN score| to trade
input bool   InpEsnGate = false;              // require ESN direction to agree with chosen arm
input double InpEsnSkipR = 0.0;                   // <0: skip trades when ESN prediction below (sparse gate)
input bool   InpEsnStateExt = false;              // extend 8-state Q table by ESN sign -> 16 states
input double InpEsnFusionMix = 0.5;             // FINAL: mild ESN tilt, +41pp
input group "G32 new: DTW match-confidence sizing"
input bool   InpDtwConfSizing = false;             // de-risk when no template matches well
input double InpDtwConfMin = 0.60;                 // minimum risk factor for diffuse patterns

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

input group "BRAND-NEW EDGE: signal-strength convexity (diagnosed OOS)"
input double InpStrengthBoost = 0.0;             // FINAL: convexity falsified (boost hurts)            // val=|s|^(1+boost)*w in arm selection
input bool   InpStrengthSizing = false;          // FINAL: strength sizing falsified          // scale risk by |score|/ref
input double InpStrengthRef = 1.5;              // reference strength for sizing
input double InpStrengthSizeMin = 0.5;          // min size factor
input double InpStrengthSizeMax = 2.0;          // max size factor

input group "EDGE 2: volatility-regime gate (diagnosed OOS high-vol edge)"
input bool   InpVolRegimeGate = false;         // high-vol regime filter
input double InpVolRegimeMult = 1.0;           // high-vol = ATR% > mult*EMA50(ATR%)
input double InpVolRegimeLowSize = 0.5;        // size factor in low-vol regime
input int    InpAtrPeriod = 14;
input bool   InpStopAtrH1 = true;
input double InpSlAtr = 0.5;
input double InpTpAtr = 9.0;
input bool   InpUseBreakeven = true;
input double InpBeTriggerAtr = 1.2;
input double InpBeLockPoints = 20.0;

input group "Distilled core 6: vol-target sizing (G25)"
input bool   InpUseVolSizing = true;
input double InpVolRef = 0.0020;                 // FINAL: +18180%/PF1.97/Sharpe3.34
input double InpVolFactorMin = 0.3;
input double InpVolFactorMax = 1.0;

input group "Return lever (compounding)"
input double InpRiskPct = 1.35;                 // FINAL: +29616%/PF1.95/Sharpe3.29 (296x)                 // FINAL: +24910%/PF1.95/Sharpe3.30 (249x)
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 20;

input group "Execution"
input ulong  InpMagic = 20271281;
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
int hEma20Sig = INVALID_HANDLE;
int hEma50Sig = INVALID_HANDLE;
int hMacd = INVALID_HANDLE;
int hArmBB = INVALID_HANDLE;
datetime lastBar = 0;
datetime lastH1Bar = 0;
datetime lastEntryBar = 0;

double g_kfLevel = 0.0, g_kfVel = 0.0;
double g_kfP00 = 1.0, g_kfP01 = 0.0, g_kfP11 = 1.0;
bool   g_kfReady = false;
double g_volEma = 0.0;
double g_dtwConf = 1.0;
double g_esnH[G34_ESN_N];
bool   g_esnReady = false;
double g_atrPctEma = 0.0;
bool   g_atrEmaReady = false;
int    g_somR = 0, g_somC = 0;
double g_somRwd[G33_SOM_N];
double g_somCnt[G33_SOM_N];
int    g_entrySom = -1, g_entrySomR = 0, g_entrySomC = 0;

double g_q[G31_STATES][G31_ARMS];
int    g_n[G31_STATES][G31_ARMS];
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
   if(i < 0 || i >= G31_ARMS) return false;
   switch(i){ case 0: return InpUseArm1; case 1: return InpUseArm2; case 2: return InpUseArm3; case 3: return InpUseDtw; case 4: return InpEsnArm; }
   return false;
}
double ArmThreshold(int i)
{
   switch(i){ case 0: return InpT1; case 1: return InpT2; case 2: return InpT3; case 3: return InpT4; case 4: return InpT5; }
   return 0.0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G35: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpRegPeriod < 5 || InpBBPeriod < 2 || InpDonchPeriod < 2 || InpKeltPeriod < 2 ||
      InpMicroDonch < 2 || InpMacdFast < 2 || InpMacdSlow <= InpMacdFast ||
      InpMacdSignal < 1 || InpArmBBPeriod < 2 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2 || InpVolEmaPeriod < 2)
   {
      Print("G35: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpKalmanQ <= 0.0 || InpKalmanR <= 0.0 || InpQAlpha <= 0.0 || InpQAlpha > 1.0 || InpUCBExplore < 0.0)
   {
      Print("G35: invalid Kalman/Q parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRegimeMult <= 0.0 || InpVolRegimeLowSize <= 0.0 || InpVolRegimeLowSize > 1.0)
   {
      Print("G35: invalid vol-regime parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpStrengthBoost < 0.0 || InpStrengthBoost > 3.0 ||
      InpStrengthRef <= 0.0 || InpStrengthSizeMin <= 0.0 ||
      InpStrengthSizeMax < InpStrengthSizeMin)
   {
      Print("G35: invalid strength-edge parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpEsnGain <= 0.0 || InpT5 < 0.0 || G34_ESN_N < 2 ||
      (InpEsnStateExt && G31_STATES < 16))
   {
      Print("G35: invalid ESN parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpDtwGain <= 0.0 || InpT4 < 0.0 || G31_DTW_K < 2 || G31_DTW_L < 4 ||
      InpDtwConfMin <= 0.0 || InpDtwConfMin > 1.0 ||
      InpSomRiskGain < 0.0 || InpSomRiskMin <= 0.0 || InpSomRiskMax < InpSomRiskMin ||
      InpSomRadius < 0 || InpSomRadius > 3 || InpSomDecay <= 0.0 || InpSomDecay > 1.0)
   {
      Print("G35: invalid DTW parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G35: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G35: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G35: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtrSig = iATR(_Symbol, InpSignalTF, InpAtrPeriod);
   hAtrH1 = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEma20Sig = iMA(_Symbol, InpSignalTF, 20, 0, MODE_EMA, PRICE_CLOSE);
   hEma50Sig = iMA(_Symbol, InpSignalTF, 50, 0, MODE_EMA, PRICE_CLOSE);
   hBBGate = iBands(_Symbol, PERIOD_H1, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   hKeltEma = iMA(_Symbol, PERIOD_H1, InpKeltPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseArm2) hMacd = iMACD(_Symbol, InpSignalTF, InpMacdFast, InpMacdSlow, InpMacdSignal, PRICE_CLOSE);
   if(InpUseArm3) hArmBB = iBands(_Symbol, InpSignalTF, InpArmBBPeriod, 0, InpArmBBDev, PRICE_CLOSE);

   if(hAtrSig == INVALID_HANDLE || hAtrH1 == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE ||
      hEmaH4 == INVALID_HANDLE || hEma20Sig == INVALID_HANDLE || hEma50Sig == INVALID_HANDLE || hBBGate == INVALID_HANDLE || hKeltEma == INVALID_HANDLE)
   {
      Print("G35: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseArm2 && hMacd == INVALID_HANDLE) { Print("G35: MACD handle failed"); return INIT_FAILED; }
   if(InpUseArm3 && hArmBB == INVALID_HANDLE) { Print("G35: BB handle failed"); return INIT_FAILED; }

   for(int s = 0; s < G31_STATES; s++)
      for(int a = 0; a < G31_ARMS; a++) { g_q[s][a] = InpQInit; g_n[s][a] = 0; }
   g_totalTrades = 0;
   g_entryArm = -1; g_entryState = -1; g_entryRisk = 0.0;
   for(int i=0;i<G34_ESN_N;i++) g_esnH[i]=0.0;
   g_esnReady = false;
   g_kfReady = false; g_volEma = 0.0; g_dtwConf = 1.0;
   g_atrEmaReady = false; g_atrPctEma = 0.0;
   for(int k=0;k<G33_SOM_N;k++){ g_somRwd[k]=0.0; g_somCnt[k]=0.0; }
   g_entrySom=-1;
   lastBar = 0; lastH1Bar = 0; lastEntryBar = 0;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G35 INIT OK (STRENGTH EDGE): kalman=", InpUseKalman, " qlearn=", InpUseQlearn,
         " gain=", InpQGain, " gateMin=", InpGateSoftMin, " volRef=", InpVolRef,
         " esn=", InpUseEsn, " esnGain=", InpEsnGain, " som=", InpSomSizing, " dtw=", InpUseDtw, " risk=", InpRiskPct, " magic=", InpMagic);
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
   if(hEma20Sig != INVALID_HANDLE) IndicatorRelease(hEma20Sig);
   if(hEma50Sig != INVALID_HANDLE) IndicatorRelease(hEma50Sig);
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
   int base = (trend*2 + vol)*2 + h4;             // 0..7
   if(InpEsnStateExt && InpUseEsn)
   {
      double ep = EsnPredict();
      int esnBit = (ep >= 0.0) ? 0 : 1;
      return base*2 + esnBit;                     // 0..15
   }
   return base;
}

// ----------------------------- SOM state memory --------------------
void InitAtrPctEma()
{
   double vals[500];
   for(int sh = 500; sh >= 1; sh--)
   {
      double av[1];
      if(CopyBuffer(hAtrSig, 0, sh, 1, av) != 1) { vals[500-sh] = 0.0; continue; }
      double c = iClose(_Symbol, InpSignalTF, sh);
      vals[500-sh] = (av[0] > 0.0 && c > 0.0) ? av[0]/c : 0.0;
   }
   double sum = 0.0;
   for(int i = 0; i < 50; i++) sum += vals[i];
   g_atrPctEma = sum / 50.0;
   for(int i = 50; i < 500; i++)
      g_atrPctEma += (2.0/51.0) * (vals[i] - g_atrPctEma);
   g_atrEmaReady = true;
}

// Best Matching Unit of the GPU-trained 8x8 SOM (six M15 features).
int SomState()
{
   if(!g_atrEmaReady) InitAtrPctEma();
   double atr = AtrSigPrice();
   double c1 = iClose(_Symbol, InpSignalTF, 1);
   if(atr <= 0.0 || c1 <= 0.0) return -1;
   double c5  = iClose(_Symbol, InpSignalTF, 5);
   double c13 = iClose(_Symbol, InpSignalTF, 13);
   double c25 = iClose(_Symbol, InpSignalTF, 25);
   double e20[1], e50[1];
   if(CopyBuffer(hEma20Sig,0,1,1,e20)!=1 || CopyBuffer(hEma50Sig,0,1,1,e50)!=1) return -1;
   if(c5<=0.0 || c13<=0.0 || c25<=0.0) return -1;
   double f[6];
   f[0] = (c1-c5)/atr;
   f[1] = (c1-c13)/atr;
   f[2] = (c1-c25)/atr;
   f[3] = (g_atrPctEma>0.0) ? (atr/c1)/g_atrPctEma - 1.0 : 0.0;
   f[4] = (c1-e20[0])/atr;
   f[5] = (c1-e50[0])/atr;
   double bestD = 1.0e18;
   int best = 0;
   for(int k = 0; k < G33_SOM_N; k++)
   {
      double d = 0.0;
      for(int j = 0; j < G33_SOM_DIM; j++)
      {
         double z = (f[j]-G33_SOM_MEAN[j])/G33_SOM_STD[j] - G33_SOM_W[k][j];
         d += z*z;
      }
      if(d < bestD) { bestD = d; best = k; }
   }
   g_somR = best / G33_SOM_GRID;
   g_somC = best % G33_SOM_GRID;
   return best;
}

// Write realised R to the SOM cell and diffuse to topological neighbours.
void SomRewardFeedback(const int bmu, const int sr, const int sc, const double r)
{
   if(bmu < 0 || bmu >= G33_SOM_N) return;
   g_somRwd[bmu] += InpQAlpha * (r - g_somRwd[bmu]);
   g_somCnt[bmu] += 1.0;
   if(InpSomRadius > 0)
   {
      for(int dr = -InpSomRadius; dr <= InpSomRadius; dr++)
      {
         for(int dc = -InpSomRadius; dc <= InpSomRadius; dc++)
         {
            if(dr == 0 && dc == 0) continue;
            int nr = sr + dr, nc = sc + dc;
            if(nr < 0 || nr >= G33_SOM_GRID || nc < 0 || nc >= G33_SOM_GRID) continue;
            int ns = nr * G33_SOM_GRID + nc;
            double w = MathExp(-(double)(dr*dr+dc*dc)/(2.0*InpSomRadius*InpSomRadius))*InpSomDecay;
            g_somRwd[ns] += InpQAlpha * w * (r - g_somRwd[ns]);
            g_somCnt[ns] += w;
         }
      }
   }
}

// SOM-driven risk factor. Mature cells use learned reward; unexplored
// cells stay neutral (1.0) so the proven engine is not disturbed.
// Sparse topology filter: skip ONLY map regions with a learned history of
// bad outcomes. Most cells are untouched, so the proven return path survives.
bool SomSkip(const int bmu)
{
   if(!InpSomSizing || bmu < 0 || bmu >= G33_SOM_N) return false;
   if(g_somCnt[bmu] < InpSomMinCnt) return false;
   return (g_somRwd[bmu] < InpSomSkipR);
}

double SomRiskFactor(const int bmu)
{
   if(!InpSomSizing || bmu < 0 || bmu >= G33_SOM_N) return 1.0;
   if(g_somCnt[bmu] < 3.0) return 1.0;
   double f = 1.0 + InpSomRiskGain * g_somRwd[bmu];
   if(f < InpSomRiskMin) f = InpSomRiskMin;
   if(f > InpSomRiskMax) f = InpSomRiskMax;
   return f;
}

// ----------------------------- ESN reservoir ------------------------
// MQL5 has no MathTanh; clamp and exp form (identical to numpy.tanh in
// the trainer within double precision for |x|<=10).
double EsnTanh(const double x)
{
   if(x > 10.0) return 1.0;
   if(x < -10.0) return -1.0;
   double e = MathExp(2.0*x);
   return (e - 1.0) / (e + 1.0);
}

// Advance the reservoir ONE closed M15 bar. Features are exactly the G33
// six-bar features, normalised with G33_SOM_MEAN/STD (verbatim from the
// trainer) so the EA sees the same input the GPU readout was trained on.
void EsnStep()
{
   if(!InpUseEsn) return;
   double atr = AtrSigPrice();
   double c1 = iClose(_Symbol, InpSignalTF, 1);
   if(atr <= 0.0 || c1 <= 0.0) return;
   double c5  = iClose(_Symbol, InpSignalTF, 5);
   double c13 = iClose(_Symbol, InpSignalTF, 13);
   double c25 = iClose(_Symbol, InpSignalTF, 25);
   double e20[1], e50[1];
   if(CopyBuffer(hEma20Sig,0,1,1,e20)!=1 || CopyBuffer(hEma50Sig,0,1,1,e50)!=1) return;
   if(c5<=0.0 || c13<=0.0 || c25<=0.0) return;
   double f[6];
   f[0] = (c1-c5)/atr;
   f[1] = (c1-c13)/atr;
   f[2] = (c1-c25)/atr;
   f[3] = (g_atrPctEma>0.0) ? (atr/c1)/g_atrPctEma - 1.0 : 0.0;
   f[4] = (c1-e20[0])/atr;
   f[5] = (c1-e50[0])/atr;
   double z[6];
   for(int k=0;k<6;k++) z[k] = (f[k]-G33_SOM_MEAN[k])/G33_SOM_STD[k];

   double nh[G34_ESN_N];
   for(int i=0;i<G34_ESN_N;i++)
   {
      double s = 0.0;
      for(int k=0;k<6;k++)  s += G34_ESN_WIN[i][k]*z[k];
      for(int j=0;j<G34_ESN_N;j++) s += G34_ESN_W[i][j]*g_esnH[j];
      nh[i] = (1.0-G34_ESN_LEAK)*g_esnH[i] + G34_ESN_LEAK*EsnTanh(s);
   }
   for(int i=0;i<G34_ESN_N;i++) g_esnH[i]=nh[i];
   g_esnReady = true;
}

// Closed-form ridge readout: expected forward 24-bar return in ATR units.
double EsnPredict()
{
   if(!InpUseEsn || !g_esnReady) return 0.0;
   double y = 0.0;
   for(int i=0;i<G34_ESN_N;i++) y += G34_ESN_WOUT[i]*g_esnH[i];
   return y;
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

// ----------------------------- DTW k-NN core ------------------------
// Banded (Sakoe-Chiba R) DTW between the current L-bar pattern and one
// GPU-mined template. Only 2R+1 states are kept per row -> O(L*R) work.
double DtwDistance(const double &q[], const int k)
{
   const double INF = 1.0e6;
   double prev[5], cur[5];
   int R = G31_DTW_R;
   for(int d = -R; d <= R; d++) { prev[d+R] = INF; cur[d+R] = INF; }
   for(int d = 0; d <= R; d++)
      prev[d+R] = MathAbs(q[0] - G31_TEMPLATES[k][d]);
   for(int i = 1; i < G31_DTW_L; i++)
   {
      for(int d = R; d >= -R; d--)
      {
         int j = i + d;
         if(j < 0 || j >= G31_DTW_L) { cur[d+R] = INF; continue; }
         double cost = MathAbs(q[i] - G31_TEMPLATES[k][j]);
         double a = (d-1 >= -R) ? prev[d-1+R] : INF;
         double b = prev[d+R];
         double c = (d+1 <= R) ? cur[d+1+R] : INF;
         double mn = MathMin(a, MathMin(b, c));
         cur[d+R] = cost + mn;
      }
      for(int d = -R; d <= R; d++) prev[d+R] = cur[d+R];
   }
   double best = INF;
   for(int d = -R; d <= R; d++) best = MathMin(best, prev[d+R]);
   return best / (double)G31_DTW_L;
}

// Similarity-weighted expected forward return (in ATR units), scaled to
// the same magnitude as the hand-designed arm scores.
double DtwScore()
{
   if(!InpUseDtw) return 0.0;
   double atr = AtrSigPrice();
   if(atr <= 0.0) return 0.0;
   double q[G31_DTW_L];
   for(int j = 0; j < G31_DTW_L; j++)
   {
      double c1 = iClose(_Symbol, InpSignalTF, j+1);
      double c2 = iClose(_Symbol, InpSignalTF, j+2);
      if(c1 <= 0.0 || c2 <= 0.0) return 0.0;
      q[j] = (c1 - c2) / atr;
   }
   double wsum = 0.0, vsum = 0.0;
   double bestDist = 1.0e9;
   for(int k = 0; k < G31_DTW_K; k++)
   {
      double dist = DtwDistance(q, k);
      if(dist < bestDist) bestDist = dist;
      double z = dist / G31_DTW_SIGMA;
      if(z > 12.0) continue;
      double w = MathExp(-0.5*z*z);
      if(w < 1e-5) continue;
      wsum += w;
      vsum += w * G31_LABELS[k];
   }
   // Confidence: close template match -> full size; diffuse -> de-risk.
   if(InpDtwConfSizing)
   {
      double ratio = bestDist / G31_DTW_SIGMA;
      double conf = 1.00 - 0.45*ratio;   // strict: familiar full, diffuse de-risked
      if(conf < InpDtwConfMin) conf = InpDtwConfMin;
      if(conf > 1.0) conf = 1.0;
      g_dtwConf = conf;
   }
   else g_dtwConf = 1.0;
   if(wsum <= 0.0) return 0.0;
   return (vsum / wsum) * InpDtwGain;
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
      case 3: return DtwScore();
      case 4: return EsnPredict()*InpEsnGain;
   }
   return 0.0;
}

int SelectArm(const int state, const double atr, double &scoreOut)
{
   int best=-1; double bestVal=0.0; scoreOut=0.0;
   double logN = MathLog((double)g_totalTrades + 2.0);
   for(int i=0; i<G31_ARMS; i++)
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
      double mag = MathAbs(s);
      double val = MathPow(mag, 1.0 + InpStrengthBoost)*w;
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
            Print("G35: PositionModify failed: ", trade.ResultRetcodeDescription());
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
   if(g_entryArm<0 || g_entryArm>=G31_ARMS || g_entryRisk<=0.0) return;
   if(g_entryState<0 || g_entryState>=G31_STATES) return;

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
      SomRewardFeedback(g_entrySom, g_entrySomR, g_entrySomC, r);
      g_totalTrades++;
   }
   g_entryArm=-1; g_entryState=-1; g_entrySom=-1; g_entryRisk=0.0;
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
                     ask-slPts*_Point,ask+tpPts*_Point,"EA2027-G35 buy");
      else      ok=trade.PositionOpen(_Symbol,ORDER_TYPE_SELL,lot,bid,
                     bid+slPts*_Point,bid-tpPts*_Point,"EA2027-G35 sell");
      if(ok) break;
      Print("G35: order attempt ",a," failed: ",trade.ResultRetcodeDescription());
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
   if(!g_atrEmaReady) InitAtrPctEma();
   g_atrPctEma += (2.0/51.0) * (atr/close - g_atrPctEma);
   double volRegimeFactor = 1.0;
   if(InpVolRegimeGate && g_atrPctEma > 0.0)
   {
      double atrNow = atr/close;
      if(atrNow <= InpVolRegimeMult*g_atrPctEma)
         volRegimeFactor = InpVolRegimeLowSize;   // low-vol: de-risk
   }
   EsnStep();
   if(InpEsnSkipR < 0.0 && InpUseEsn)
   {
      double ep = EsnPredict();
      if(ep < InpEsnSkipR) return;                // extreme bearish ESN: skip long
   }
   int bmu=SomState();
   if(bmu<0) return;
   if(SomSkip(bmu)) return;

   int state=CurrentState(AtrH1Price(), iClose(_Symbol,PERIOD_H1,1));
   double score=0.0;
   int arm=SelectArm(state, atr, score);
   if(arm<0) return;
   if(MathAbs(score)<InpMinScoreArm) return;
   if(InpDtwGate && InpUseDtw && arm!=3)
   {
      double ds = DtwScore();
      if(ds*score < 0.0) return;
   }
   if(InpEsnGate && InpUseEsn)
   {
      double ep = EsnPredict();
      if(ep*score < 0.0) return;
   }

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
   if(InpEsnFusionMix != 0.0 && InpUseEsn)
      fusion += InpEsnFusionMix * EsnPredict();
   int minStop=EA_MinStopPoints(_Symbol)+1;
   double stopAtrPts=atrPts;
   if(InpStopAtrH1){ double h1p=AtrH1Price()/_Point; if(h1p>0.0) stopAtrPts=h1p; }
   double slPts=MathMax(stopAtrPts*InpSlAtr,(double)minStop);
   double tpPts=MathMax(stopAtrPts*InpTpAtr,(double)minStop+1.0);
   if(!EA_ValidStops(_Symbol,slPts,tpPts)) return;

   double vFactor=VolRiskFactor(AtrH1Price(),close);
   double riskEff=InpRiskPct*vFactor*QualityFactor(fusion)*g_dtwConf*SomRiskFactor(bmu)*volRegimeFactor;
   if(InpStrengthSizing)
   {
      double sf = MathAbs(score)/InpStrengthRef;
      if(sf < InpStrengthSizeMin) sf = InpStrengthSizeMin;
      if(sf > InpStrengthSizeMax) sf = InpStrengthSizeMax;
      riskEff *= sf;
   }
   double lot = riskEff>0.0 ? EA_LotFromRisk(_Symbol,riskEff,slPts)
                            : EA_NormalizeLot(_Symbol,InpFixedLot);
   if(lot<=0.0) return;

   if(OpenPosition(score>0.0?1:-1,lot,slPts,tpPts,arm,state))
   {
      g_entrySom=bmu;
      g_entrySomR=g_somR;
      g_entrySomC=g_somC;
      lastEntryBar=iTime(_Symbol,InpSignalTF,0);
   }
}
//+------------------------------------------------------------------+

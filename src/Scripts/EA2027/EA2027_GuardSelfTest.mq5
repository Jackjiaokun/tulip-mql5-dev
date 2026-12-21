//+------------------------------------------------------------------+
//| EA2027 guard library compile & runtime self-test                  |
//| Verifies the hardened baseline libraries compile cleanly and that  |
//| numeric/indicator/risk guards behave defensively.                  |
//| Run once in MetaTrader 5; prints PASS/FAIL lines to Experts log.   |
//+------------------------------------------------------------------+
#property strict
#property script_show_inputs

#include <EA2027/EAFramework.mqh>
#include <EA2027/IndicatorGuard.mqh>
#include <EA2027/RiskGuard.mqh>
#include <EA2027/OnnxModel.mqh>

int OnStart(void)
{
   int failures = 0;

   // 1. MathGuard numeric safety
   double zero = 0.0;
   double nanVal = zero / zero;
   if(EA_IsFinite(1.5) && !EA_IsFinite(nanVal)) Print("PASS MathGuard finite");
   else { Print("FAIL MathGuard finite"); failures++; }

   if(EA_Clamp(5.0, 0.0, 2.0) == 2.0 && EA_Clamp(-3.0, 0.0, 2.0) == 0.0)
      Print("PASS MathGuard clamp");
   else { Print("FAIL MathGuard clamp"); failures++; }

   if(EA_SafeDiv(10.0, 0.0, -1.0) == -1.0 && EA_SafeDiv(10.0, 2.0, 0.0) == 5.0)
      Print("PASS MathGuard safe-div");
   else { Print("FAIL MathGuard safe-div"); failures++; }

   if(MathAbs(EA_TanhFast(0.0)) < 1e-9 && EA_Sigmoid(0.0) == 0.5)
      Print("PASS MathGuard tanh/sigmoid");
   else { Print("FAIL MathGuard tanh/sigmoid"); failures++; }

   // 2. IndicatorGuard handle safety
   CIndicatorGuard guard("SELFTEST");
   double buf[];
   if(!guard.Copy(INVALID_HANDLE, 0, 0, 5, buf)) Print("PASS IndicatorGuard invalid handle");
   else { Print("FAIL IndicatorGuard invalid handle"); failures++; }
   guard.ReleaseAll();

   // 3. RiskGuard graceful degradation
   CEA_RiskGuard risk;
   risk.Init("SELFTEST", 5.0, 25.0, 1, 0, 0);
   string reason = "";
   if(!risk.CanOpen("", 20270000, 0.1, reason) && reason == "symbol_not_ready")
      Print("PASS RiskGuard empty symbol");
   else { Print("FAIL RiskGuard empty symbol"); failures++; }

   // 4. OnnxModel defensive Predict before Load
   COnnxModel model;
   float x[] = { 1.0f, 2.0f };
   float y[] = { 0.0f };
   if(!model.Predict(x, y) && !model.IsReady() && model.FailureCount() == 0)
      Print("PASS OnnxModel unloaded guard");
   else { Print("FAIL OnnxModel unloaded guard"); failures++; }

   PrintFormat("SELFTEST done: %d failure(s), lib %s", failures, EA2027_LIB_VERSION);
   return(failures == 0 ? 0 : 1);
}

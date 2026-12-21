//+------------------------------------------------------------------+
//| EA2027 numeric safety primitives                                  |
//| Defensive math helpers shared by EA, indicators and ONNX wrappers. |
//| MQL5 note: MathIsNaN() does not exist; use MathIsValidNumber().    |
//| All functions are pure, allocation-free and side-effect free.      |
//+------------------------------------------------------------------+
#ifndef __EA2027_MATH_GUARD_MQH__
#define __EA2027_MATH_GUARD_MQH__

// True for finite doubles only (rejects NaN and +/-Inf).
bool EA_IsFinite(const double v)
{
   return MathIsValidNumber(v);
}

// Clamp v into [lo, hi]; tolerates reversed bounds and non-finite input.
double EA_Clamp(const double v, const double lo, const double hi)
{
   if(!EA_IsFinite(v)) return lo;
   double a = lo, b = hi;
   if(!EA_IsFinite(a)) a = 0.0;
   if(!EA_IsFinite(b)) b = a;
   if(a > b) { double t = a; a = b; b = t; }
   if(v < a) return a;
   if(v > b) return b;
   return v;
}

// Division with explicit fallback for zero / non-finite operands.
double EA_SafeDiv(const double num, const double den, const double fallback = 0.0)
{
   if(!EA_IsFinite(num) || !EA_IsFinite(den)) return fallback;
   if(MathAbs(den) < 1e-12) return fallback;
   double r = num / den;
   if(!EA_IsFinite(r)) return fallback;
   return r;
}

// Fast tanh, numerically stable, no MathTanH dependency (MQL5 build-safe).
double EA_TanhFast(const double x)
{
   if(!EA_IsFinite(x)) return 0.0;
   double v = EA_Clamp(x, -10.0, 10.0);
   double e = MathExp(-2.0 * v);
   return (1.0 - e) / (1.0 + e);
}

// Logistic sigmoid with overflow protection.
double EA_Sigmoid(const double x)
{
   if(!EA_IsFinite(x)) return 0.5;
   if(x >= 0.0)
   {
      double e = MathExp(-x);
      return 1.0 / (1.0 + e);
   }
   double e = MathExp(x);
   return e / (1.0 + e);
}

// Safe square root; returns fallback for negative or non-finite values.
double EA_SafeSqrt(const double v, const double fallback = 0.0)
{
   if(!EA_IsFinite(v) || v < 0.0) return fallback;
   return MathSqrt(v);
}

// Round to broker volume step and derive decimal digits from step itself.
int EA_StepDigits(const double step)
{
   if(!EA_IsFinite(step) || step <= 0.0) return 2;
   int digits = 0;
   double s = step;
   while(s < 1.0 && digits < 8) { s *= 10.0; digits++; }
   return digits;
}

double EA_RoundStep(const double v, const double step, const double fallback = 0.0)
{
   if(!EA_IsFinite(v) || !EA_IsFinite(step) || step <= 0.0) return fallback;
   double q = MathFloor(v / step + 0.5) * step;
   if(!EA_IsFinite(q)) return fallback;
   return NormalizeDouble(q, EA_StepDigits(step));
}

// True when every element of a double array is finite.
bool EA_FiniteArray(const double &arr[])
{
   int n = ArraySize(arr);
   for(int i = 0; i < n; i++)
      if(!EA_IsFinite(arr[i])) return false;
   return true;
}

// True when every element of a float array is finite (ONNX inputs/outputs).
bool EA_FiniteFloatArray(const float &arr[])
{
   int n = ArraySize(arr);
   for(int i = 0; i < n; i++)
      if(!EA_IsFinite((double)arr[i])) return false;
   return true;
}

#endif // __EA2027_MATH_GUARD_MQH__

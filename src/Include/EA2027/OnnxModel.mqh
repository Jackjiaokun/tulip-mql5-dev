//+------------------------------------------------------------------+
//| EA2027 ONNX inference wrapper                                     |
//| Thin, defensive wrapper over MetaTrader 5 native ONNX API         |
//| (OnnxCreate / OnnxSetInputShape / OnnxRun / OnnxRelease).          |
//|                                                                    |
//| Models are standard .onnx files placed in <terminal>/MQL5/Files/   |
//| (the sandbox path). sync.ps1 copies models/EA2027_N01.onnx there.  |
//| PyTorch/onnxruntime training side: scripts\onnx_train.py.          |
//+------------------------------------------------------------------+
#ifndef __EA2027_ONNX_MODEL_MQH__
#define __EA2027_ONNX_MODEL_MQH__

// MQL5 ONNX flags (from MQL5 standard headers).
#ifndef ONNX_DEFAULT
#define ONNX_DEFAULT                     0x0000
#endif
#ifndef ONNX_DEBUG_LOGS
#define ONNX_DEBUG_LOGS                  0x0001
#endif
#ifndef ONNX_FLOATING_POINT_OPTIMIZATION
#define ONNX_FLOATING_POINT_OPTIMIZATION 0x0002
#endif

class COnnxModel
{
private:
   long    m_handle;
   string  m_file;
   bool    m_ready;
   int     m_inCount;
   int     m_outCount;

public:
   COnnxModel(void) : m_handle(INVALID_HANDLE), m_file(""), m_ready(false),
                      m_inCount(0), m_outCount(0) {}

   ~COnnxModel(void) { Release(); }

   // Load a .onnx file from MQL5/Files/ (sandbox-relative filename).
   bool Load(const string filename, const uint flags = ONNX_DEFAULT)
   {
      Release();
      m_file = filename;
      m_handle = OnnxCreate(filename, flags);
      if(m_handle == INVALID_HANDLE)
      {
         PrintFormat("ONNX: OnnxCreate('%s') failed, err=%d", filename, GetLastError());
         return false;
      }
      m_inCount  = (int)OnnxGetInputCount(m_handle);
      m_outCount = (int)OnnxGetOutputCount(m_handle);
      m_ready = true;
      PrintFormat("ONNX loaded '%s': %d input(s), %d output(s)", filename, m_inCount, m_outCount);
      return true;
   }

   // Load a .onnx model from an in-memory byte buffer (e.g. a model compiled
   // into the EA via OnnxModelData.mqh). This is the deterministic path for
   // the strategy tester, where agent sandboxes reset MQL5\Files at run start.
   bool LoadFromBuffer(const uchar &model[], const uint flags = ONNX_DEFAULT)
   {
      Release();
      m_file = "<buffer>";
      m_handle = OnnxCreateFromBuffer(model, flags);
      if(m_handle == INVALID_HANDLE)
      {
         PrintFormat("ONNX: OnnxCreateFromBuffer failed, err=%d", GetLastError());
         return false;
      }
      m_inCount  = (int)OnnxGetInputCount(m_handle);
      m_outCount = (int)OnnxGetOutputCount(m_handle);
      m_ready = true;
      PrintFormat("ONNX loaded from buffer (%d bytes): %d input(s), %d output(s)",
                  ArraySize(model), m_inCount, m_outCount);
      return true;
   }

   bool IsReady(void) const { return m_ready; }
   int  InputCount(void) const { return m_inCount; }
   int  OutputCount(void) const { return m_outCount; }

   // Pin the batch dimension of a dynamic input to 1, e.g. shape[] = {1, 8}.
   bool SetInputShape(const uint index, const long &shape[])
   {
      if(!m_ready) return false;
      if(!OnnxSetInputShape(m_handle, index, shape))
      {
         PrintFormat("ONNX: OnnxSetInputShape(%d) failed, err=%d", index, GetLastError());
         return false;
      }
      return true;
   }

   bool SetOutputShape(const uint index, const long &shape[])
   {
      if(!m_ready) return false;
      if(!OnnxSetOutputShape(m_handle, index, shape))
      {
         PrintFormat("ONNX: OnnxSetOutputShape(%d) failed, err=%d", index, GetLastError());
         return false;
      }
      return true;
   }

   // Single-input / single-output inference with flat float arrays.
   // inputs[]  length must equal the product of the input shape (e.g. 8).
   // outputs[] length must equal the product of the output shape (e.g. 3).
   bool Predict(const float &inputs[], float &outputs[])
   {
      if(!m_ready)
      {
         Print("ONNX: Predict called before Load");
         return false;
      }
      if(!OnnxRun(m_handle, ONNX_DEFAULT, inputs, outputs))
      {
         PrintFormat("ONNX: OnnxRun failed, err=%d", GetLastError());
         return false;
      }
      return true;
   }

   void Release(void)
   {
      if(m_handle != INVALID_HANDLE)
      {
         OnnxRelease(m_handle);
         m_handle = INVALID_HANDLE;
      }
      m_ready = false;
      m_inCount = 0;
      m_outCount = 0;
   }
};

#endif // __EA2027_ONNX_MODEL_MQH__

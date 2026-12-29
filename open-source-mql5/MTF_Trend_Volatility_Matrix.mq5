//+------------------------------------------------------------------+
//|                                  MTF_Trend_Volatility_Matrix.mq5 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef MTFM_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property description "Non-repainting 6-timeframe Trend, RSI Momentum and ATR Volatility Percentile Matrix."
#property description "Evaluates strictly closed bars across M5..D1, auto-adapts to Dark/Light charts,"
#property description "and exposes 3 iCustom() buffers (ConfluenceScore, VolPercentile, AlignedBias)."
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   3

#property indicator_label1  "ConfluenceScore"
#property indicator_type1   DRAW_NONE

#property indicator_label2  "VolPercentile"
#property indicator_type2   DRAW_NONE

#property indicator_label3  "AlignedBias"
#property indicator_type3   DRAW_NONE
#endif

//--- Enumerations
enum ENUM_MTFM_THEME
  {
   MTFM_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   MTFM_THEME_DARK  = 1, // Obsidian Dark
   MTFM_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_MTFM_CORNER
  {
   MTFM_TOP_LEFT     = 0, // Top Left
   MTFM_TOP_RIGHT    = 1, // Top Right
   MTFM_BOTTOM_LEFT  = 2, // Bottom Left
   MTFM_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- Inputs
input group "=== 1. Timeframes ==="
input ENUM_TIMEFRAMES  InpTf1           = PERIOD_M5;        // Timeframe 1
input ENUM_TIMEFRAMES  InpTf2           = PERIOD_M15;       // Timeframe 2
input ENUM_TIMEFRAMES  InpTf3           = PERIOD_M30;       // Timeframe 3
input ENUM_TIMEFRAMES  InpTf4           = PERIOD_H1;        // Timeframe 4
input ENUM_TIMEFRAMES  InpTf5           = PERIOD_H4;        // Timeframe 5
input ENUM_TIMEFRAMES  InpTf6           = PERIOD_D1;        // Timeframe 6

input group "=== 2. Indicators & Regime Thresholds ==="
input int              InpFastEma       = 21;               // Fast EMA period
input int              InpSlowEma       = 55;               // Slow EMA period
input int              InpRsiPeriod     = 14;               // RSI period
input int              InpAtrPeriod     = 14;               // ATR period
input int              InpVolRankBars   = 100;              // ATR percentile lookback bars
input int              InpMinConfluence = 4;                // Min aligned score (1..6)

input group "=== 3. Dashboard Panel & Theme ==="
input bool             InpShowPanel     = true;             // Show on-chart matrix panel
input ENUM_MTFM_THEME  InpTheme         = MTFM_THEME_AUTO;  // Color palette mode
input ENUM_MTFM_CORNER InpPanelCorner   = MTFM_TOP_RIGHT;   // Panel corner anchor
input int              InpPanelX        = 14;               // Horizontal margin (px)
input int              InpPanelY        = 20;               // Vertical margin (px)

//--- Constants
#define MTFM_PFX     "MTFM_"
#define MTFM_PANEL_W 314
#define MTFM_PANEL_H 198
#define MTFM_TF_CNT  6

//--- Indicator Buffers
double BufScore[];
double BufVolPct[];
double BufBias[];

//--- Runtime State
ENUM_TIMEFRAMES g_tfs[MTFM_TF_CNT];
int    g_hFast[MTFM_TF_CNT];
int    g_hSlow[MTFM_TF_CNT];
int    g_hRsi[MTFM_TF_CNT];
int    g_hAtr[MTFM_TF_CNT];
int    g_hChartAtr    = INVALID_HANDLE;
bool   g_darkTheme    = true;
bool   g_panelBuilt   = false;
int    g_lastScore    = 0;
double g_lastVolPct   = 50.0;
int    g_lastBias     = 0;
ulong  g_lastThemeMs  = 0;
ulong  g_lastRefreshMs = 0;

//+------------------------------------------------------------------+
//| Pure Logic Helpers (directly tested via MTFM_UNIT_TEST)          |
//+------------------------------------------------------------------+
int ClassifyTrendRegime(const double emaFast1,
                        const double emaFast2,
                        const double emaSlow1)
  {
   if(emaFast1 <= 0.0 || emaSlow1 <= 0.0 || emaFast2 <= 0.0)
      return 0;
   if(emaFast1 > emaSlow1 && emaFast1 >= emaFast2)
      return 1;
   if(emaFast1 < emaSlow1 && emaFast1 <= emaFast2)
      return -1;
   return 0;
  }

int ClassifyRsiZone(const double rsiVal)
  {
   if(rsiVal >= 55.0)
      return 1;
   if(rsiVal <= 45.0)
      return -1;
   return 0;
  }

double ComputePercentileRank(const double &vals[],
                             const int count,
                             const double currentVal)
  {
   if(count <= 0)
      return 0.0;
   int leq = 0;
   for(int i = 0; i < count; i++)
     {
      if(vals[i] <= currentVal)
         leq++;
     }
   return ((double)leq / (double)count) * 100.0;
  }

string ClassifyVolRegime(const double pct)
  {
   if(pct < 25.0)
      return "LOW";
   if(pct >= 75.0)
      return "HIGH";
   return "NORM";
  }

int ComputeAlignedBias(const int score,
                       const int minScore)
  {
   int thr = MathMax(1, MathMin(MTFM_TF_CNT, minScore));
   if(score >= thr)
      return 1;
   if(score <= -thr)
      return -1;
   return 0;
  }

ENUM_BASE_CORNER BaseCornerFromMtf(const ENUM_MTFM_CORNER c)
  {
   if(c == MTFM_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == MTFM_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == MTFM_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

//+------------------------------------------------------------------+
//| UI & Chart Helpers                                               |
//+------------------------------------------------------------------+
string TfShortName(const ENUM_TIMEFRAMES tf)
  {
   string s = EnumToString(tf);
   StringReplace(s, "PERIOD_", "");
   return s;
  }

bool IsChartBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

void DeletePanelObjects()
  {
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, MTFM_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void MkRect(const string nm,
            const ENUM_BASE_CORNER corner,
            const int x,
            const int y,
            const int w,
            const int h,
            const color bg,
            const color brd)
  {
   ObjectCreate(0, nm, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, brd);
   ObjectSetInteger(0, nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nm, OBJPROP_BACK, false);
  }

void MkLbl(const string nm,
           const ENUM_BASE_CORNER corner,
           const int x,
           const int y,
           const string txt,
           const color clr,
           const int sz = 8,
           const bool bold = false)
  {
   ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetString(0, nm, OBJPROP_FONT, bold ? "Segoe UI Bold" : "Segoe UI");
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, sz);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nm, OBJPROP_BACK, false);
  }

void SetLbl(const string nm,
            const string txt,
            const color clr)
  {
   if(ObjectFind(0, nm) < 0)
      return;
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
  }

void BuildPanel()
  {
   DeletePanelObjects();
   if(!InpShowPanel)
     {
      g_panelBuilt = false;
      return;
     }

   ENUM_BASE_CORNER corner = BaseCornerFromMtf(InpPanelCorner);
   bool rightEdge = (InpPanelCorner == MTFM_TOP_RIGHT || InpPanelCorner == MTFM_BOTTOM_RIGHT);
   bool botEdge   = (InpPanelCorner == MTFM_BOTTOM_LEFT || InpPanelCorner == MTFM_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpPanelX + MTFM_PANEL_W) : InpPanelX;
   int rectY = botEdge   ? (InpPanelY + MTFM_PANEL_H) : InpPanelY;
   int leftX = rightEdge ? (rectX - 10) : (InpPanelX + 10);
   int xSign = rightEdge ? -1 : 1;
   int topY  = botEdge   ? (InpPanelY + MTFM_PANEL_H - 7) : (InpPanelY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_darkTheme ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_darkTheme ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_darkTheme ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_darkTheme ? C'241,245,249' : C'15,23,42';
   color cMut = g_darkTheme ? C'148,163,184' : C'71,85,105';

   MkRect(MTFM_PFX + "BG",  corner, rectX, rectY, MTFM_PANEL_W, MTFM_PANEL_H, cBg, cBrd);
   MkRect(MTFM_PFX + "HDR", corner, rectX, rectY, MTFM_PANEL_W, 24, cHdr, cBrd);
   MkLbl(MTFM_PFX + "TITLE", corner, leftX, topY, "MTF TREND & VOL MATRIX", cTxt, 8, true);

   // Column headers
   int colOff[4] = {0, 56, 134, 210};
   string colNm[4] = {"TF", "TREND", "RSI", "VOL %"};
   for(int c = 0; c < 4; c++)
      MkLbl(MTFM_PFX + "CH" + IntegerToString(c), corner, leftX + xSign * colOff[c], topY + dir * 24, colNm[c], cMut, 7, true);

   // 6 timeframe rows
   for(int r = 0; r < MTFM_TF_CNT; r++)
     {
      int ry = topY + dir * (44 + r * 19);
      string sr = IntegerToString(r);
      MkLbl(MTFM_PFX + "R" + sr + "_TF",  corner, leftX + xSign * colOff[0], ry, TfShortName(g_tfs[r]), cTxt, 8, true);
      MkLbl(MTFM_PFX + "R" + sr + "_TR",  corner, leftX + xSign * colOff[1], ry, "--", cMut, 8, true);
      MkLbl(MTFM_PFX + "R" + sr + "_RSI", corner, leftX + xSign * colOff[2], ry, "--", cMut, 8, false);
      MkLbl(MTFM_PFX + "R" + sr + "_VOL", corner, leftX + xSign * colOff[3], ry, "--", cMut, 8, false);
     }

   // Footer bar
   int ftY = botEdge ? (InpPanelY + 34) : (InpPanelY + MTFM_PANEL_H - 34);
   MkRect(MTFM_PFX + "FTR", corner, rectX, ftY, MTFM_PANEL_W, 34, cHdr, cBrd);
   MkLbl(MTFM_PFX + "SUM",  corner, leftX, topY + dir * 165, "Confluence: --", cTxt, 8, true);
   MkLbl(MTFM_PFX + "REG",  corner, leftX + xSign * 204, topY + dir * 165, "ATR --%", cMut, 8, true);
   g_panelBuilt = true;
  }

void RefreshMatrix()
  {
   color cBull = g_darkTheme ? C'52,211,153'  : C'5,150,105';
   color cBear = g_darkTheme ? C'248,113,113' : C'220,38,38';
   color cNeut = g_darkTheme ? C'148,163,184' : C'71,85,105';
   color cAmb  = g_darkTheme ? C'251,191,36'  : C'217,119,6';
   color cTxt  = g_darkTheme ? C'241,245,249' : C'15,23,42';

   int lookback = MathMax(20, MathMin(500, InpVolRankBars));
   int totalScore = 0;

   for(int r = 0; r < MTFM_TF_CNT; r++)
     {
      string sr = IntegerToString(r);
      double fArr[2], sArr[1], rsiArr[1];
      bool okF = (g_hFast[r] != INVALID_HANDLE && CopyBuffer(g_hFast[r], 0, 1, 2, fArr) == 2);
      bool okS = (g_hSlow[r] != INVALID_HANDLE && CopyBuffer(g_hSlow[r], 0, 1, 1, sArr) == 1);
      bool okR = (g_hRsi[r]  != INVALID_HANDLE && CopyBuffer(g_hRsi[r],  0, 1, 1, rsiArr) == 1);

      int tr = 0;
      if(okF && okS)
        {
         // CopyBuffer returns oldest first (index 0 = shift 2, index 1 = shift 1)
         tr = ClassifyTrendRegime(fArr[1], fArr[0], sArr[0]);
         totalScore += tr;
        }
      string trTxt = (tr > 0) ? "BULL ^" : ((tr < 0) ? "BEAR v" : "FLAT -");
      color  trClr = (tr > 0) ? cBull    : ((tr < 0) ? cBear    : cNeut);
      if(!okF || !okS)
        {
         trTxt = "--";
         trClr = cNeut;
        }

      string rsiTxt = "--";
      color  rsiClr = cNeut;
      if(okR)
        {
         int rz = ClassifyRsiZone(rsiArr[0]);
         rsiTxt = StringFormat("%.1f", rsiArr[0]);
         rsiClr = (rz > 0) ? cBull : ((rz < 0) ? cBear : cTxt);
        }

      string volTxt = "--";
      color  volClr = cNeut;
      if(g_hAtr[r] != INVALID_HANDLE)
        {
         double aArr[];
         int got = CopyBuffer(g_hAtr[r], 0, 1, lookback, aArr);
         if(got >= 10)
           {
            double pct = ComputePercentileRank(aArr, got, aArr[got - 1]);
            string reg = ClassifyVolRegime(pct);
            volTxt = StringFormat("%.0f%% %s", pct, reg);
            volClr = (reg == "HIGH") ? cAmb : ((reg == "LOW") ? cNeut : cTxt);
           }
        }

      SetLbl(MTFM_PFX + "R" + sr + "_TR",  trTxt,  trClr);
      SetLbl(MTFM_PFX + "R" + sr + "_RSI", rsiTxt, rsiClr);
      SetLbl(MTFM_PFX + "R" + sr + "_VOL", volTxt, volClr);
     }

   // Chart timeframe ATR percentile for buffer 1
   double chartVolPct = 50.0;
   if(g_hChartAtr != INVALID_HANDLE)
     {
      double ca[];
      int got = CopyBuffer(g_hChartAtr, 0, 1, lookback, ca);
      if(got >= 10)
         chartVolPct = ComputePercentileRank(ca, got, ca[got - 1]);
     }

   int bias = ComputeAlignedBias(totalScore, InpMinConfluence);
   g_lastScore  = totalScore;
   g_lastVolPct = chartVolPct;
   g_lastBias   = bias;

   string biasTag = (bias > 0) ? "ALIGNED BULL" : ((bias < 0) ? "ALIGNED BEAR" : "MIXED");
   color  biasClr = (bias > 0) ? cBull          : ((bias < 0) ? cBear          : cNeut);
   string regTag  = ClassifyVolRegime(chartVolPct);
   color  regClr  = (regTag == "HIGH") ? cAmb : cTxt;

   SetLbl(MTFM_PFX + "SUM", StringFormat("Score: %+d/6  %s", totalScore, biasTag), biasClr);
   SetLbl(MTFM_PFX + "REG", StringFormat("ATR %.0f%% %s", chartVolPct, regTag), regClr);
  }

//+------------------------------------------------------------------+
//| MT5 Lifecycle Handlers (excluded under MTFM_UNIT_TEST)           |
//+------------------------------------------------------------------+
#ifndef MTFM_UNIT_TEST
int OnInit()
  {
   SetIndexBuffer(0, BufScore,  INDICATOR_DATA);
   SetIndexBuffer(1, BufVolPct, INDICATOR_DATA);
   SetIndexBuffer(2, BufBias,   INDICATOR_DATA);
   IndicatorSetString(INDICATOR_SHORTNAME, "MTF Trend & Vol Matrix");

   g_tfs[0] = InpTf1;
   g_tfs[1] = InpTf2;
   g_tfs[2] = InpTf3;
   g_tfs[3] = InpTf4;
   g_tfs[4] = InpTf5;
   g_tfs[5] = InpTf6;

   int fPer = MathMax(2, InpFastEma);
   int sPer = MathMax(fPer + 1, InpSlowEma);
   int rPer = MathMax(2, InpRsiPeriod);
   int aPer = MathMax(2, InpAtrPeriod);

   for(int i = 0; i < MTFM_TF_CNT; i++)
     {
      g_hFast[i] = iMA(_Symbol,  g_tfs[i], fPer, 0, MODE_EMA, PRICE_CLOSE);
      g_hSlow[i] = iMA(_Symbol,  g_tfs[i], sPer, 0, MODE_EMA, PRICE_CLOSE);
      g_hRsi[i]  = iRSI(_Symbol, g_tfs[i], rPer, PRICE_CLOSE);
      g_hAtr[i]  = iATR(_Symbol, g_tfs[i], aPer);
     }
   g_hChartAtr = iATR(_Symbol, _Period, aPer);

   g_darkTheme = (InpTheme == MTFM_THEME_AUTO) ? (!IsChartBgLight()) : (InpTheme == MTFM_THEME_DARK);
   BuildPanel();
   RefreshMatrix();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   for(int i = 0; i < MTFM_TF_CNT; i++)
     {
      if(g_hFast[i] != INVALID_HANDLE) IndicatorRelease(g_hFast[i]);
      if(g_hSlow[i] != INVALID_HANDLE) IndicatorRelease(g_hSlow[i]);
      if(g_hRsi[i]  != INVALID_HANDLE) IndicatorRelease(g_hRsi[i]);
      if(g_hAtr[i]  != INVALID_HANDLE) IndicatorRelease(g_hAtr[i]);
     }
   if(g_hChartAtr != INVALID_HANDLE)
      IndicatorRelease(g_hChartAtr);
   DeletePanelObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   ulong now = GetTickCount64();
   if(InpTheme == MTFM_THEME_AUTO && (g_lastThemeMs == 0 || now - g_lastThemeMs >= 1000))
     {
      g_lastThemeMs = now;
      bool wantDark = !IsChartBgLight();
      if(wantDark != g_darkTheme)
        {
         g_darkTheme = wantDark;
         BuildPanel();
         RefreshMatrix();
         ChartRedraw(0);
         return;
        }
     }
   if(g_lastRefreshMs == 0 || now - g_lastRefreshMs >= 1000)
     {
      g_lastRefreshMs = now;
      if(!g_panelBuilt && InpShowPanel)
         BuildPanel();
      RefreshMatrix();
      ChartRedraw(0);
     }
  }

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
   if(rates_total < 2)
      return 0;

   if(prev_calculated != rates_total)
      RefreshMatrix();

   // Expose latest closed-bar confluence telemetry via iCustom buffers
   int last = rates_total - 1;
   if(prev_calculated <= 0)
     {
      for(int i = 0; i < last; i++)
        {
         BufScore[i]  = 0.0;
         BufVolPct[i] = 50.0;
         BufBias[i]   = 0.0;
        }
     }
   BufScore[last]  = (double)g_lastScore;
   BufVolPct[last] = g_lastVolPct;
   BufBias[last]   = (double)g_lastBias;
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+

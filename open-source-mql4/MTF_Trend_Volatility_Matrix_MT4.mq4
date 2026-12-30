//+------------------------------------------------------------------+
//|                              MTF_Trend_Volatility_Matrix_MT4.mq4 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef MTFM4_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property strict
#property description "Non-repainting 6-timeframe Trend, RSI Momentum and ATR Volatility Percentile Matrix for MT4."
#property description "Evaluates strictly closed bars across M5..D1, auto-adapts to Dark/Light charts,"
#property description "and exposes 3 iCustom() buffers (ConfluenceScore, VolPercentile, AlignedBias)."
#property indicator_chart_window
#property indicator_buffers 3

#property indicator_label1  "ConfluenceScore"
#property indicator_type1   DRAW_NONE

#property indicator_label2  "VolPercentile"
#property indicator_type2   DRAW_NONE

#property indicator_label3  "AlignedBias"
#property indicator_type3   DRAW_NONE
#endif

//--- Enumerations
enum ENUM_MTFM4_THEME
  {
   MTFM4_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   MTFM4_THEME_DARK  = 1, // Obsidian Dark
   MTFM4_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_MTFM4_CORNER
  {
   MTFM4_TOP_LEFT     = 0, // Top Left
   MTFM4_TOP_RIGHT    = 1, // Top Right
   MTFM4_BOTTOM_LEFT  = 2, // Bottom Left
   MTFM4_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- 1. Timeframes
extern ENUM_TIMEFRAMES   InpTf1           = PERIOD_M5;        // Timeframe 1
extern ENUM_TIMEFRAMES   InpTf2           = PERIOD_M15;       // Timeframe 2
extern ENUM_TIMEFRAMES   InpTf3           = PERIOD_M30;       // Timeframe 3
extern ENUM_TIMEFRAMES   InpTf4           = PERIOD_H1;        // Timeframe 4
extern ENUM_TIMEFRAMES   InpTf5           = PERIOD_H4;        // Timeframe 5
extern ENUM_TIMEFRAMES   InpTf6           = PERIOD_D1;        // Timeframe 6

//--- 2. Indicators & Regime Thresholds
extern int               InpFastEma       = 21;               // Fast EMA period
extern int               InpSlowEma       = 55;               // Slow EMA period
extern int               InpRsiPeriod     = 14;               // RSI period
extern int               InpAtrPeriod     = 14;               // ATR period
extern int               InpVolRankBars   = 100;              // ATR percentile lookback bars
extern int               InpMinConfluence = 4;                // Min aligned score (1..6)

//--- 3. Dashboard Panel & Theme
extern bool              InpShowPanel     = true;             // Show on-chart matrix panel
extern ENUM_MTFM4_THEME  InpTheme         = MTFM4_THEME_AUTO; // Color palette mode
extern ENUM_MTFM4_CORNER InpPanelCorner   = MTFM4_TOP_RIGHT;  // Panel corner anchor
extern int               InpPanelX        = 14;               // Horizontal margin (px)
extern int               InpPanelY        = 20;               // Vertical margin (px)

//--- Constants
#define MTFM4_PFX     "MTFM4_"
#define MTFM4_PANEL_W 314
#define MTFM4_PANEL_H 198
#define MTFM4_TF_CNT  6

//--- Indicator Buffers (series-indexed: [0] = newest bar)
double BufScore4[];
double BufVolPct4[];
double BufBias4[];

//--- Runtime State
ENUM_TIMEFRAMES g_mt4Tfs[MTFM4_TF_CNT];
bool   g_mt4Dark      = true;
bool   g_mt4Built     = false;
int    g_mt4Score     = 0;
double g_mt4VolPct    = 50.0;
int    g_mt4Bias      = 0;
uint   g_mt4ThemeMs   = 0;
uint   g_mt4RefreshMs = 0;

//+------------------------------------------------------------------+
//| Pure Logic Helpers (directly tested via MTFM4_UNIT_TEST)         |
//+------------------------------------------------------------------+
int Mtfm4_ClassifyTrend(const double emaFast1,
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

int Mtfm4_ClassifyRsi(const double rsiVal)
  {
   if(rsiVal >= 55.0)
      return 1;
   if(rsiVal <= 45.0)
      return -1;
   return 0;
  }

double Mtfm4_PercentileRank(const double &vals[],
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

string Mtfm4_VolRegime(const double pct)
  {
   if(pct < 25.0)
      return "LOW";
   if(pct >= 75.0)
      return "HIGH";
   return "NORM";
  }

int Mtfm4_AlignedBias(const int score,
                      const int minScore)
  {
   int thr = MathMax(1, MathMin(MTFM4_TF_CNT, minScore));
   if(score >= thr)
      return 1;
   if(score <= -thr)
      return -1;
   return 0;
  }

ENUM_BASE_CORNER Mtfm4_BaseCorner(const ENUM_MTFM4_CORNER c)
  {
   if(c == MTFM4_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == MTFM4_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == MTFM4_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

string Mtfm4_TfShortName(const ENUM_TIMEFRAMES tf)
  {
   switch(tf)
     {
      case PERIOD_M1:  return "M1";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      case PERIOD_D1:  return "D1";
      case PERIOD_W1:  return "W1";
      case PERIOD_MN1: return "MN1";
      default:
        {
         string s = EnumToString(tf);
         StringReplace(s, "PERIOD_", "");
         return s;
        }
     }
  }

//+------------------------------------------------------------------+
//| UI & MQL4 Lifecycle (excluded under MTFM4_UNIT_TEST)             |
//+------------------------------------------------------------------+
#ifndef MTFM4_UNIT_TEST
bool Mtfm4_IsBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

void Mtfm4_DeleteObjects()
  {
   for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i);
      if(StringFind(nm, MTFM4_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void Mtfm4_MkRect(const string nm,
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

void Mtfm4_MkLbl(const string nm,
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

void Mtfm4_SetLbl(const string nm, const string txt, const color clr)
  {
   if(ObjectFind(0, nm) < 0)
      return;
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
  }

void Mtfm4_BuildPanel()
  {
   Mtfm4_DeleteObjects();
   if(!InpShowPanel)
     {
      g_mt4Built = false;
      return;
     }

   ENUM_BASE_CORNER corner = Mtfm4_BaseCorner(InpPanelCorner);
   bool rightEdge = (InpPanelCorner == MTFM4_TOP_RIGHT || InpPanelCorner == MTFM4_BOTTOM_RIGHT);
   bool botEdge   = (InpPanelCorner == MTFM4_BOTTOM_LEFT || InpPanelCorner == MTFM4_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpPanelX + MTFM4_PANEL_W) : InpPanelX;
   int rectY = botEdge   ? (InpPanelY + MTFM4_PANEL_H) : InpPanelY;
   int leftX = rightEdge ? (rectX - 10) : (InpPanelX + 10);
   int xSign = rightEdge ? -1 : 1;
   int topY  = botEdge   ? (InpPanelY + MTFM4_PANEL_H - 7) : (InpPanelY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_mt4Dark ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_mt4Dark ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_mt4Dark ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_mt4Dark ? C'241,245,249' : C'15,23,42';
   color cMut = g_mt4Dark ? C'148,163,184' : C'71,85,105';

   Mtfm4_MkRect(MTFM4_PFX + "BG",  corner, rectX, rectY, MTFM4_PANEL_W, MTFM4_PANEL_H, cBg, cBrd);
   Mtfm4_MkRect(MTFM4_PFX + "HDR", corner, rectX, rectY, MTFM4_PANEL_W, 24, cHdr, cBrd);
   Mtfm4_MkLbl(MTFM4_PFX + "TITLE", corner, leftX, topY, "MTF TREND & VOL MATRIX", cTxt, 8, true);

   int colOff[4] = {0, 56, 134, 210};
   string colNm[4] = {"TF", "TREND", "RSI", "VOL %"};
   for(int c = 0; c < 4; c++)
      Mtfm4_MkLbl(MTFM4_PFX + "CH" + IntegerToString(c), corner, leftX + xSign * colOff[c], topY + dir * 24, colNm[c], cMut, 7, true);

   for(int r = 0; r < MTFM4_TF_CNT; r++)
     {
      int ry = topY + dir * (44 + r * 19);
      string sr = IntegerToString(r);
      Mtfm4_MkLbl(MTFM4_PFX + "R" + sr + "_TF",  corner, leftX + xSign * colOff[0], ry, Mtfm4_TfShortName(g_mt4Tfs[r]), cTxt, 8, true);
      Mtfm4_MkLbl(MTFM4_PFX + "R" + sr + "_TR",  corner, leftX + xSign * colOff[1], ry, "--", cMut, 8, true);
      Mtfm4_MkLbl(MTFM4_PFX + "R" + sr + "_RSI", corner, leftX + xSign * colOff[2], ry, "--", cMut, 8, false);
      Mtfm4_MkLbl(MTFM4_PFX + "R" + sr + "_VOL", corner, leftX + xSign * colOff[3], ry, "--", cMut, 8, false);
     }

   int ftY = botEdge ? (InpPanelY + 34) : (InpPanelY + MTFM4_PANEL_H - 34);
   Mtfm4_MkRect(MTFM4_PFX + "FTR", corner, rectX, ftY, MTFM4_PANEL_W, 34, cHdr, cBrd);
   Mtfm4_MkLbl(MTFM4_PFX + "SUM", corner, leftX, topY + dir * 165, "Confluence: --", cTxt, 8, true);
   Mtfm4_MkLbl(MTFM4_PFX + "REG", corner, leftX + xSign * 204, topY + dir * 165, "ATR --%", cMut, 8, true);
   g_mt4Built = true;
  }

void Mtfm4_Refresh()
  {
   color cBull = g_mt4Dark ? C'52,211,153'  : C'5,150,105';
   color cBear = g_mt4Dark ? C'248,113,113' : C'220,38,38';
   color cNeut = g_mt4Dark ? C'148,163,184' : C'71,85,105';
   color cAmb  = g_mt4Dark ? C'251,191,36'  : C'217,119,6';
   color cTxt  = g_mt4Dark ? C'241,245,249' : C'15,23,42';

   int fPer = MathMax(2, InpFastEma);
   int sPer = MathMax(fPer + 1, InpSlowEma);
   int rPer = MathMax(2, InpRsiPeriod);
   int aPer = MathMax(2, InpAtrPeriod);
   int lookback = MathMax(20, MathMin(500, InpVolRankBars));
   int totalScore = 0;
   double atrVals[];
   ArrayResize(atrVals, lookback);

   for(int r = 0; r < MTFM4_TF_CNT; r++)
     {
      string sr = IntegerToString(r);
      ENUM_TIMEFRAMES tf = g_mt4Tfs[r];
      int bars = iBars(NULL, tf);

      string trTxt = "--"; color trClr = cNeut;
      if(bars > sPer + 5)
        {
         double f1 = iMA(NULL, tf, fPer, 0, MODE_EMA, PRICE_CLOSE, 1);
         double f2 = iMA(NULL, tf, fPer, 0, MODE_EMA, PRICE_CLOSE, 2);
         double s1 = iMA(NULL, tf, sPer, 0, MODE_EMA, PRICE_CLOSE, 1);
         int tr = Mtfm4_ClassifyTrend(f1, f2, s1);
         totalScore += tr;
         trTxt = (tr > 0) ? "BULL ^" : ((tr < 0) ? "BEAR v" : "FLAT -");
         trClr = (tr > 0) ? cBull    : ((tr < 0) ? cBear    : cNeut);
        }

      string rsiTxt = "--"; color rsiClr = cNeut;
      if(bars > rPer + 5)
        {
         double rv = iRSI(NULL, tf, rPer, PRICE_CLOSE, 1);
         int rz = Mtfm4_ClassifyRsi(rv);
         rsiTxt = StringFormat("%.1f", rv);
         rsiClr = (rz > 0) ? cBull : ((rz < 0) ? cBear : cTxt);
        }

      string volTxt = "--"; color volClr = cNeut;
      if(bars > aPer + 12)
        {
         int cnt = MathMin(lookback, bars - aPer - 2);
         if(cnt >= 10)
           {
            for(int k = 0; k < cnt; k++)
               atrVals[k] = iATR(NULL, tf, aPer, k + 1);
            double pct = Mtfm4_PercentileRank(atrVals, cnt, atrVals[0]);
            string reg = Mtfm4_VolRegime(pct);
            volTxt = StringFormat("%.0f%% %s", pct, reg);
            volClr = (reg == "HIGH") ? cAmb : ((reg == "LOW") ? cNeut : cTxt);
           }
        }

      Mtfm4_SetLbl(MTFM4_PFX + "R" + sr + "_TR",  trTxt,  trClr);
      Mtfm4_SetLbl(MTFM4_PFX + "R" + sr + "_RSI", rsiTxt, rsiClr);
      Mtfm4_SetLbl(MTFM4_PFX + "R" + sr + "_VOL", volTxt, volClr);
     }

   // Chart timeframe ATR percentile for Buffer 1
   double chartVolPct = 50.0;
   int cBars = iBars(NULL, 0);
   if(cBars > aPer + 12)
     {
      int cnt = MathMin(lookback, cBars - aPer - 2);
      if(cnt >= 10)
        {
         for(int k = 0; k < cnt; k++)
            atrVals[k] = iATR(NULL, 0, aPer, k + 1);
         chartVolPct = Mtfm4_PercentileRank(atrVals, cnt, atrVals[0]);
        }
     }

   int bias = Mtfm4_AlignedBias(totalScore, InpMinConfluence);
   g_mt4Score  = totalScore;
   g_mt4VolPct = chartVolPct;
   g_mt4Bias   = bias;

   string biasTag = (bias > 0) ? "ALIGNED BULL" : ((bias < 0) ? "ALIGNED BEAR" : "MIXED");
   color  biasClr = (bias > 0) ? cBull          : ((bias < 0) ? cBear          : cNeut);
   string regTag  = Mtfm4_VolRegime(chartVolPct);
   color  regClr  = (regTag == "HIGH") ? cAmb : cTxt;

   Mtfm4_SetLbl(MTFM4_PFX + "SUM", StringFormat("Score: %+d/6  %s", totalScore, biasTag), biasClr);
   Mtfm4_SetLbl(MTFM4_PFX + "REG", StringFormat("ATR %.0f%% %s", chartVolPct, regTag), regClr);
  }

int OnInit()
  {
   SetIndexBuffer(0, BufScore4);
   SetIndexBuffer(1, BufVolPct4);
   SetIndexBuffer(2, BufBias4);
   SetIndexLabel(0, "ConfluenceScore");
   SetIndexLabel(1, "VolPercentile");
   SetIndexLabel(2, "AlignedBias");
   SetIndexStyle(0, DRAW_NONE);
   SetIndexStyle(1, DRAW_NONE);
   SetIndexStyle(2, DRAW_NONE);

   IndicatorShortName("MTF Trend & Vol Matrix");

   g_mt4Tfs[0] = InpTf1;
   g_mt4Tfs[1] = InpTf2;
   g_mt4Tfs[2] = InpTf3;
   g_mt4Tfs[3] = InpTf4;
   g_mt4Tfs[4] = InpTf5;
   g_mt4Tfs[5] = InpTf6;

   g_mt4Dark = (InpTheme == MTFM4_THEME_AUTO) ? (!Mtfm4_IsBgLight()) : (InpTheme == MTFM4_THEME_DARK);
   Mtfm4_BuildPanel();
   Mtfm4_Refresh();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Mtfm4_DeleteObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   uint now = GetTickCount();
   if(InpTheme == MTFM4_THEME_AUTO && (g_mt4ThemeMs == 0 || (uint)(now - g_mt4ThemeMs) >= 1000))
     {
      g_mt4ThemeMs = now;
      bool wantDark = !Mtfm4_IsBgLight();
      if(wantDark != g_mt4Dark)
        {
         g_mt4Dark = wantDark;
         Mtfm4_BuildPanel();
         Mtfm4_Refresh();
         ChartRedraw(0);
         return;
        }
     }
   if(g_mt4RefreshMs == 0 || (uint)(now - g_mt4RefreshMs) >= 1000)
     {
      g_mt4RefreshMs = now;
      if(!g_mt4Built && InpShowPanel)
         Mtfm4_BuildPanel();
      Mtfm4_Refresh();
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
      Mtfm4_Refresh();

   if(prev_calculated <= 0)
     {
      for(int i = rates_total - 1; i >= 1; i--)
        {
         BufScore4[i]  = 0.0;
         BufVolPct4[i] = 50.0;
         BufBias4[i]   = 0.0;
        }
     }
   BufScore4[0]  = (double)g_mt4Score;
   BufVolPct4[0] = g_mt4VolPct;
   BufBias4[0]   = (double)g_mt4Bias;
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+

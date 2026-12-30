//+------------------------------------------------------------------+
//|                             ATR_Chandelier_Trailing_Stop_MT4.mq4 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef CHAND4_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property strict
#property description "Self-contained ATR Chandelier Trailing Stop for MetaTrader 4 with Wilder smoothing,"
#property description "monotonic ratchet, reversal dots, persistent calculation buffers, auto Dark/Light badge"
#property description "and 5 non-repainting iCustom() outputs."
#property indicator_chart_window
#property indicator_buffers 5

#property indicator_label1  "Long Stop"
#property indicator_type1   DRAW_LINE
#property indicator_color1  C'16,185,129'
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

#property indicator_label2  "Short Stop"
#property indicator_type2   DRAW_LINE
#property indicator_color2  C'239,68,68'
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

#property indicator_label3  "Flip Long"
#property indicator_type3   DRAW_ARROW
#property indicator_color3  C'16,185,129'
#property indicator_width3  2

#property indicator_label4  "Flip Short"
#property indicator_type4   DRAW_ARROW
#property indicator_color4  C'239,68,68'
#property indicator_width4  2

#property indicator_label5  "RegimeDir"
#property indicator_type5   DRAW_NONE
#endif

//--- Enumerations
enum ENUM_CH4_THEME
  {
   CH4_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   CH4_THEME_DARK  = 1, // Obsidian Dark
   CH4_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_CH4_CORNER
  {
   CH4_TOP_LEFT     = 0, // Top Left
   CH4_TOP_RIGHT    = 1, // Top Right
   CH4_BOTTOM_LEFT  = 2, // Bottom Left
   CH4_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- 1. Chandelier Exit Parameters
extern int             InpLookback       = 22;             // Highest-High / Lowest-Low lookback
extern int             InpAtrPeriod      = 14;             // Wilder ATR period
extern double          InpAtrMult        = 3.0;            // ATR distance multiplier
extern bool            InpShowFlipArrows = true;           // Show regime reversal dots

//--- 2. Compact Status Badge & Theme
extern bool            InpShowBadge      = true;           // Show live stop / ATR badge
extern ENUM_CH4_THEME  InpTheme          = CH4_THEME_AUTO; // Color palette mode
extern ENUM_CH4_CORNER InpBadgeCorner    = CH4_TOP_RIGHT;  // Badge corner anchor
extern int             InpBadgeX         = 14;             // Badge horizontal margin (px)
extern int             InpBadgeY         = 20;             // Badge vertical margin (px)

//--- Constants
#define CHAND4_PFX     "CHAND4_"
#define CHAND4_BADGE_W 236
#define CHAND4_BADGE_H 68

//--- Plotted Buffers (0..4) + Hidden Persistent State Buffers (5..7)
double BufLong4[];
double BufShort4[];
double BufFlipL4[];
double BufFlipS4[];
double BufDir4[];
double CalcAtr4[];
double CalcLongRaw4[];
double CalcShortRaw4[];

//--- Runtime State
bool   g_ch4Dark      = true;
bool   g_ch4Built     = false;
int    g_ch4LastDir   = 1;
double g_ch4LastStop  = 0.0;
double g_ch4LastAtr   = 0.0;
double g_ch4LastDist  = 0.0;
uint   g_ch4ThemeMs   = 0;

//+------------------------------------------------------------------+
//| Pure Calculation Helpers (directly tested via CHAND4_UNIT_TEST)  |
//+------------------------------------------------------------------+
double Chand4_TrueRange(const double high,
                        const double low,
                        const double prevClose)
  {
   double r1 = high - low;
   double r2 = MathAbs(high - prevClose);
   double r3 = MathAbs(low  - prevClose);
   return MathMax(r1, MathMax(r2, r3));
  }

void Chand4_StepBar(const double hh,
                    const double ll,
                    const double atr,
                    const double mult,
                    const double close,
                    const double prevClose,
                    const int prevDir,
                    const double prevLongStop,
                    const double prevShortStop,
                    int &outDir,
                    double &outLongStop,
                    double &outShortStop,
                    bool &outFlipped)
  {
   double m = MathMax(0.0, mult);
   double rawLong  = hh - m * atr;
   double rawShort = ll + m * atr;

   double longStop  = (prevLongStop > 0.0 && prevClose > prevLongStop)
                      ? MathMax(rawLong, prevLongStop)
                      : rawLong;
   double shortStop = (prevShortStop > 0.0 && prevClose < prevShortStop)
                      ? MathMin(rawShort, prevShortStop)
                      : rawShort;

   int dir = (prevDir == 0) ? 1 : prevDir;
   bool flipped = false;

   if(dir <= 0 && prevShortStop > 0.0 && close > prevShortStop)
     {
      dir = 1;
      flipped = true;
     }
   else if(dir >= 0 && prevLongStop > 0.0 && close < prevLongStop)
     {
      dir = -1;
      flipped = true;
     }

   outDir       = dir;
   outLongStop  = longStop;
   outShortStop = shortStop;
   outFlipped   = flipped;
  }

ENUM_BASE_CORNER Chand4_BaseCorner(const ENUM_CH4_CORNER c)
  {
   if(c == CH4_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == CH4_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == CH4_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

//+------------------------------------------------------------------+
//| Theme, Badge & MQL4 Lifecycle (excluded under CHAND4_UNIT_TEST)  |
//+------------------------------------------------------------------+
#ifndef CHAND4_UNIT_TEST
bool Chand4_IsBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

void Chand4_DeleteObjects()
  {
   for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i);
      if(StringFind(nm, CHAND4_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void Chand4_ApplyPlotColors()
  {
   color cLong  = g_ch4Dark ? C'16,185,129' : C'5,150,105';
   color cShort = g_ch4Dark ? C'239,68,68'  : C'220,38,38';

   SetIndexStyle(0, DRAW_LINE, STYLE_SOLID, 2, cLong);
   SetIndexStyle(1, DRAW_LINE, STYLE_SOLID, 2, cShort);
   SetIndexStyle(2, InpShowFlipArrows ? DRAW_ARROW : DRAW_NONE, STYLE_SOLID, 2, cLong);
   SetIndexStyle(3, InpShowFlipArrows ? DRAW_ARROW : DRAW_NONE, STYLE_SOLID, 2, cShort);
   SetIndexArrow(2, 159);
   SetIndexArrow(3, 159);
  }

void Chand4_BuildBadge()
  {
   Chand4_DeleteObjects();
   if(!InpShowBadge)
     {
      g_ch4Built = false;
      return;
     }

   ENUM_BASE_CORNER corner = Chand4_BaseCorner(InpBadgeCorner);
   bool rightEdge = (InpBadgeCorner == CH4_TOP_RIGHT || InpBadgeCorner == CH4_BOTTOM_RIGHT);
   bool botEdge   = (InpBadgeCorner == CH4_BOTTOM_LEFT || InpBadgeCorner == CH4_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpBadgeX + CHAND4_BADGE_W) : InpBadgeX;
   int rectY = botEdge   ? (InpBadgeY + CHAND4_BADGE_H) : InpBadgeY;
   int padX  = rightEdge ? (rectX - 10) : (InpBadgeX + 10);
   int topY  = botEdge   ? (InpBadgeY + CHAND4_BADGE_H - 7) : (InpBadgeY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_ch4Dark ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_ch4Dark ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_ch4Dark ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_ch4Dark ? C'241,245,249' : C'15,23,42';
   color cMut = g_ch4Dark ? C'148,163,184' : C'71,85,105';
   color cAcc = g_ch4Dark ? C'16,185,129'  : C'5,150,105';

   string nmBg = CHAND4_PFX + "BG";
   ObjectCreate(0, nmBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmBg, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmBg, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmBg, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmBg, OBJPROP_XSIZE, CHAND4_BADGE_W);
   ObjectSetInteger(0, nmBg, OBJPROP_YSIZE, CHAND4_BADGE_H);
   ObjectSetInteger(0, nmBg, OBJPROP_BGCOLOR, cBg);
   ObjectSetInteger(0, nmBg, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmBg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmBg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmBg, OBJPROP_BACK, false);

   string nmHdr = CHAND4_PFX + "HDR";
   ObjectCreate(0, nmHdr, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmHdr, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmHdr, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmHdr, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmHdr, OBJPROP_XSIZE, CHAND4_BADGE_W);
   ObjectSetInteger(0, nmHdr, OBJPROP_YSIZE, 22);
   ObjectSetInteger(0, nmHdr, OBJPROP_BGCOLOR, cHdr);
   ObjectSetInteger(0, nmHdr, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmHdr, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmHdr, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmHdr, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmHdr, OBJPROP_BACK, false);

   string lblNames[3] = {"TITLE", "VAL", "INFO"};
   string lblTxts[3]  = {"CHANDELIER ATR STOP", "LONG  |  Stop: --", "Dist: --  |  ATR: --"};
   int    lblOffs[3]  = {0, 21, 40};
   int    lblSizes[3] = {8, 8, 7};
   bool   lblBolds[3] = {true, true, false};
   color  lblClrs[3];
   lblClrs[0] = cTxt;
   lblClrs[1] = cAcc;
   lblClrs[2] = cMut;

   for(int i = 0; i < 3; i++)
     {
      string nm = CHAND4_PFX + lblNames[i];
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, corner);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, padX);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, topY + dir * lblOffs[i]);
      ObjectSetString(0, nm, OBJPROP_TEXT, lblTxts[i]);
      ObjectSetString(0, nm, OBJPROP_FONT, lblBolds[i] ? "Segoe UI Bold" : "Segoe UI");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, lblSizes[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, lblClrs[i]);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
     }
   g_ch4Built = true;
  }

void Chand4_UpdateBadge()
  {
   if(!InpShowBadge)
      return;
   if(!g_ch4Built)
      Chand4_BuildBadge();

   color cDir = (g_ch4LastDir >= 0) ? (g_ch4Dark ? C'16,185,129' : C'5,150,105')
                                    : (g_ch4Dark ? C'239,68,68'  : C'220,38,38');
   string dStr = (g_ch4LastDir >= 0) ? "LONG" : "SHORT";

   string nmVal = CHAND4_PFX + "VAL";
   if(ObjectFind(0, nmVal) >= 0)
     {
      ObjectSetString(0, nmVal, OBJPROP_TEXT,
                      StringFormat("%s  |  Stop: %s", dStr, DoubleToString(g_ch4LastStop, _Digits)));
      ObjectSetInteger(0, nmVal, OBJPROP_COLOR, cDir);
     }
   string nmInfo = CHAND4_PFX + "INFO";
   if(ObjectFind(0, nmInfo) >= 0)
      ObjectSetString(0, nmInfo, OBJPROP_TEXT,
                      StringFormat("Dist: %+.2f ATR  |  ATR(%d): %s",
                                   g_ch4LastDist, MathMax(2, InpAtrPeriod), DoubleToString(g_ch4LastAtr, _Digits)));
  }

int OnInit()
  {
   IndicatorBuffers(8);
   SetIndexBuffer(0, BufLong4);
   SetIndexBuffer(1, BufShort4);
   SetIndexBuffer(2, BufFlipL4);
   SetIndexBuffer(3, BufFlipS4);
   SetIndexBuffer(4, BufDir4);
   SetIndexBuffer(5, CalcAtr4);
   SetIndexBuffer(6, CalcLongRaw4);
   SetIndexBuffer(7, CalcShortRaw4);

   SetIndexLabel(0, "Long Stop");
   SetIndexLabel(1, "Short Stop");
   SetIndexLabel(2, "Flip Long");
   SetIndexLabel(3, "Flip Short");
   SetIndexLabel(4, "RegimeDir");
   SetIndexStyle(4, DRAW_NONE);

   for(int p = 0; p < 5; p++)
      SetIndexEmptyValue(p, EMPTY_VALUE);

   IndicatorShortName("ATR Chandelier Stop");
   IndicatorDigits(_Digits);

   g_ch4Dark = (InpTheme == CH4_THEME_AUTO) ? (!Chand4_IsBgLight()) : (InpTheme == CH4_THEME_DARK);
   Chand4_ApplyPlotColors();
   Chand4_BuildBadge();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Chand4_DeleteObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   uint now = GetTickCount();
   if(InpTheme == CH4_THEME_AUTO && (g_ch4ThemeMs == 0 || (uint)(now - g_ch4ThemeMs) >= 1000))
     {
      g_ch4ThemeMs = now;
      bool wantDark = !Chand4_IsBgLight();
      if(wantDark != g_ch4Dark)
        {
         g_ch4Dark = wantDark;
         Chand4_ApplyPlotColors();
         Chand4_BuildBadge();
         Chand4_UpdateBadge();
         ChartRedraw(0);
        }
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
   int lb      = MathMax(2, InpLookback);
   int aPer    = MathMax(2, InpAtrPeriod);
   int minBars = MathMax(lb, aPer) + 2;
   if(rates_total < minBars)
      return 0;

   bool fullReset = (prev_calculated <= minBars || prev_calculated > rates_total);
   int start = fullReset ? (rates_total - 1) : (rates_total - prev_calculated);
   if(start >= rates_total)
      start = rates_total - 1;
   if(start < 0)
      start = 0;

   if(fullReset)
     {
      for(int k = rates_total - 1; k >= 0; k--)
        {
         BufLong4[k]     = EMPTY_VALUE;
         BufShort4[k]    = EMPTY_VALUE;
         BufFlipL4[k]    = EMPTY_VALUE;
         BufFlipS4[k]    = EMPTY_VALUE;
         BufDir4[k]      = 0.0;
         CalcAtr4[k]     = 0.0;
         CalcLongRaw4[k] = 0.0;
         CalcShortRaw4[k]= 0.0;
        }
     }

   // Series-indexed chronological loop: oldest (start) -> newest (0)
   for(int i = start; i >= 0; i--)
     {
      int barAge = (rates_total - 1) - i;
      if(barAge == 0)
        {
         CalcAtr4[i] = high[i] - low[i];
         continue;
        }
      double tr = Chand4_TrueRange(high[i], low[i], close[i + 1]);
      if(barAge < aPer)
        {
         CalcAtr4[i] = ((CalcAtr4[i + 1] * barAge) + tr) / (barAge + 1);
         continue;
        }
      if(barAge == aPer)
        {
         double sumTr = 0.0;
         for(int a = 1; a <= aPer; a++)
           {
            int idx = (rates_total - 1) - a;
            sumTr += Chand4_TrueRange(high[idx], low[idx], close[idx + 1]);
           }
         CalcAtr4[i] = sumTr / aPer;
        }
      else
         CalcAtr4[i] = (CalcAtr4[i + 1] * (aPer - 1) + tr) / aPer;

      if(barAge < minBars - 1)
         continue;

      double hh = high[i];
      double ll = low[i];
      for(int off = 1; off < lb; off++)
        {
         int j = i + off;
         if(j >= rates_total)
            break;
         if(high[j] > hh)
            hh = high[j];
         if(low[j] < ll)
            ll = low[j];
        }

      int    prevDir = (int)BufDir4[i + 1];
      double prevL   = CalcLongRaw4[i + 1];
      double prevS   = CalcShortRaw4[i + 1];

      int dir = 1;
      double longStop = 0.0, shortStop = 0.0;
      bool flipped = false;
      Chand4_StepBar(hh, ll, CalcAtr4[i], InpAtrMult, close[i], close[i + 1],
                     prevDir, prevL, prevS, dir, longStop, shortStop, flipped);

      CalcLongRaw4[i]  = longStop;
      CalcShortRaw4[i] = shortStop;
      BufDir4[i]       = (double)dir;

      BufLong4[i]  = (dir > 0) ? longStop  : EMPTY_VALUE;
      BufShort4[i] = (dir < 0) ? shortStop : EMPTY_VALUE;
      BufFlipL4[i] = (flipped && dir > 0) ? longStop  : EMPTY_VALUE;
      BufFlipS4[i] = (flipped && dir < 0) ? shortStop : EMPTY_VALUE;

      if(i == 0)
        {
         g_ch4LastDir  = dir;
         g_ch4LastStop = (dir > 0) ? longStop : shortStop;
         g_ch4LastAtr  = CalcAtr4[0];
         g_ch4LastDist = (CalcAtr4[0] > 1e-12) ? ((close[0] - g_ch4LastStop) / CalcAtr4[0]) : 0.0;
        }
     }

   Chand4_UpdateBadge();
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+

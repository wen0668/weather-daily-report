#!/bin/bash
# ============================================================
# 广州黄埔区每日天气播报 - 语音版
# 获取天气 → 生成中文语音 → 本地播放 + 日志记录
# ============================================================

set -euo pipefail

# --- 配置 ---
LOCATION="Huangpu+Guangzhou"        # wttr.in 位置
TTS_VOICE="zh-CN-XiaoxiaoNeural"   # edge-tts 中文女声
AUDIO_DIR="$(dirname "$0")/weather_audio"
LOG_FILE="$(dirname "$0")/weather_daily.log"
DATE_TAG=$(date '+%Y-%m-%d %H:%M')
DATE_ONLY=$(date '+%Y-%m-%d')
AUDIO_FILE="${AUDIO_DIR}/weather_${DATE_ONLY}.mp3"

# 可选：企微机器人 webhook（留空则不推送）
WECOM_WEBHOOK=""

mkdir -p "$AUDIO_DIR"

# ==============================
# 获取天气 JSON
# ==============================
RAW_JSON=$(curl -s --max-time 15 "https://wttr.in/${LOCATION}?format=j1" 2>/dev/null)

if [ -z "$RAW_JSON" ] || ! echo "$RAW_JSON" | python3 -c "import json,sys; json.load(sys.stdin)" 2>/dev/null; then
    echo "[${DATE_TAG}] ❌ 获取天气数据失败"
    exit 1
fi

# ==============================
# 生成语音播报文本
# ==============================
TTS_TEXT=$(echo "$RAW_JSON" | python3 -c "
import json, sys

d = json.load(sys.stdin)
date_str = '${DATE_ONLY}'

area = d.get('nearest_area', [{}])[0]
loc_name = area.get('areaName', [{}])[0].get('value', '?')

cc = d.get('current_condition', [{}])[0]
cur_desc  = cc.get('weatherDesc', [{}])[0].get('value', '?')
cur_temp  = cc.get('temp_C', '?')
cur_feel  = cc.get('FeelsLikeC', '?')
cur_humi  = cc.get('humidity', '?')
cur_wind  = cc.get('windspeedKmph', '?')
cur_precip = cc.get('precipMM', '0')

def cn(desc):
    low = desc.lower()
    if 'sunny' in low or 'clear' in low: return '晴天'
    if 'cloudy' in low and 'partly' in low: return '多云'
    if 'cloudy' in low or 'overcast' in low: return '阴天'
    if 'rain' in low and 'light' in low: return '小雨'
    if 'rain' in low and 'heavy' in low: return '大雨'
    if 'rain' in low and 'shower' in low: return '阵雨'
    if 'rain' in low: return '下雨'
    if 'drizzle' in low: return '毛毛雨'
    if 'thunder' in low or 'storm' in low: return '雷暴'
    if 'fog' in low or 'mist' in low or 'haze' in low: return '有雾'
    return desc

weather = d.get('weather', [])
today = weather[0] if len(weather) > 0 else {}
t_max = today.get('maxtempC', '?')
t_min = today.get('mintempC', '?')
noon = today.get('hourly', [{}])[4] if len(today.get('hourly', [])) > 4 else {}
t_desc = noon.get('weatherDesc', [{}])[0].get('value', '?') if noon.get('weatherDesc') else '?'
t_precip = noon.get('precipMM', '0')

tomorrow = weather[1] if len(weather) > 1 else {}
w_max = tomorrow.get('maxtempC', '?')
w_min = tomorrow.get('mintempC', '?')
w_noon = tomorrow.get('hourly', [{}])[4] if len(tomorrow.get('hourly', [])) > 4 else {}
w_desc = w_noon.get('weatherDesc', [{}])[0].get('value', '?') if w_noon.get('weatherDesc') else '?'
w_precip = w_noon.get('precipMM', '0')

lines = []
lines.append(f'早上好！今天是{date_str}。')
lines.append(f'现在播报广州黄埔区天气预报。')
lines.append(f'当前天气{cn(cur_desc)}，温度{cur_temp}摄氏度，体感温度{cur_feel}摄氏度。')
lines.append(f'湿度{cur_humi}%，风速每小时{cur_wind}公里。')
lines.append(f'今天白天{cn(t_desc)}，气温{t_min}到{t_max}摄氏度，降水量{t_precip}毫米。')
lines.append(f'明天{cn(w_desc)}，气温{w_min}到{w_max}摄氏度，降水量{w_precip}毫米。')
lines.append('以上就是今天的天气预报，祝您有美好的一天！')

print(' '.join(lines))
")

echo "📝 播报文本："
echo "$TTS_TEXT"

# ==============================
# 生成语音 MP3
# ==============================
echo "🎤 生成语音中..."
edge-tts --text "$TTS_TEXT" --voice "$TTS_VOICE" --write-media "$AUDIO_FILE" 2>/dev/null
AUDIO_SIZE=$(stat -c%s "$AUDIO_FILE" 2>/dev/null || echo 0)
echo "✅ 音频已生成：${AUDIO_FILE} (${AUDIO_SIZE} 字节)"

# ==============================
# 本地播放
# ==============================
echo "🔊 开始播放..."
mpv --no-video --volume=80 "$AUDIO_FILE" 2>/dev/null
echo "✅ 播放完成"

# ==============================
# 记录日志
# ==============================
{
    echo "============================================"
    echo "🕐 ${DATE_TAG}"
    echo "$TTS_TEXT"
    echo "📁 ${AUDIO_FILE}"
    echo "============================================"
} >> "$LOG_FILE"

# ==============================
# 推送到企微（可选）
# ==============================
if [ -n "$WECOM_WEBHOOK" ]; then
    TEXT_REPORT=$(echo "$TTS_TEXT" | python3 -c "
import json, sys
text = sys.stdin.read().strip()
print(json.dumps({'msgtype': 'text', 'text': {'content': text}}, ensure_ascii=False))
")
    curl -s -X POST "$WECOM_WEBHOOK" \
        -H "Content-Type: application/json" \
        -d "$TEXT_REPORT" > /dev/null 2>&1 && \
    echo "📱 已推送到企微" >> "$LOG_FILE" || \
    echo "📱 ❌ 企微推送失败" >> "$LOG_FILE"
fi

echo "✅ 天气播报完成！"
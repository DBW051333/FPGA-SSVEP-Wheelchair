"""Append Chinese glyphs, preserve all existing 16x16 glyphs, generate text ROM."""
from pathlib import Path
import json
from PIL import Image,ImageDraw,ImageFont
ROOT=Path(__file__).resolve().parents[1]
TEXTS=['脑控轮椅', '方向控制', '功能控制', '速度与求助', '等待数据', '正在初始化', '正在识别', '识别完成', '本轮无结果', '已停止', '初始化或数据故障', '自动循环识别  S4 停止', '注视翻页 循环三页', '前进', '后退', '左转', '右转', '开关机', '喇叭', '速度加', '速度减', '静音', 'SOS', '翻页', '7 Hz', '9 Hz', '11 Hz', '15 Hz', '电量', '速度', '未知', '开', '关', '结果', '等待新一轮', '页', '1 / 3', '2 / 3', '3 / 3', '--', '按键为500ms短按', '四方向为500ms动作', '注视目标即可触发', '动作后自动继续', '无结果后自动继续', '已停止', '故障重试中', '本页四个注视目标', '17 Hz', '注视中央17Hz翻页']
def main():
    chars=(ROOT/'assets/status_char_map.txt').read_text(encoding='utf8').rstrip('\r\n')
    old=len(chars)
    for text in TEXTS:
        for ch in text:
            if ch not in chars:chars+=ch
    assert len(chars)<=256
    words=[int(v,16) for v in (ROOT/'assets/status_font.hex').read_text().split()]
    assert len(words)==4096
    font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',15)
    for i in range(old,len(chars)):
        im=Image.new('L',(16,16));d=ImageDraw.Draw(im)
        box=d.textbbox((0,0),chars[i],font=font)
        d.text(((16-(box[2]-box[0]))//2-box[0],(16-(box[3]-box[1]))//2-box[1]),chars[i],font=font,fill=255)
        for y in range(16):words[i*16+y]=sum((1<<(15-x)) for x in range(16) if im.getpixel((x,y))>=96)
    (ROOT/'assets/status_char_map.txt').write_text(chars+'\n',encoding='utf8')
    (ROOT/'assets/status_font.hex').write_text(''.join(f'{v:04x}\n' for v in words))
    rom=[0]*2048
    for i,text in enumerate(TEXTS):
        for j,ch in enumerate(text):rom[i*32+j]=chars.index(ch)
    (ROOT/'assets/dashboard_text.hex').write_text(''.join(f'{v:02x}\n' for v in rom))
    (ROOT/'assets/dashboard_texts.json').write_text(json.dumps(dict(enumerate(TEXTS)),ensure_ascii=False,indent=2),encoding='utf8')
    print('Dashboard glyphs:',len(chars),'texts:',len(TEXTS))
if __name__=='__main__':main()

#!/usr/bin/env python3
"""telegram.py TAG [show|check]: tells the Telegram channel of a release: its title, the Chinese half of its notes, and buttons for the IPA and the whole notes.
show only prints the post; check also asks Telegram whether the bot may post there, and posts nothing. Needs gh, TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT (@name or -100...)"""
import html, json, os, re, subprocess, sys, urllib.error, urllib.request
LIMIT = 4096 # what Telegram takes, in UTF-16 units, without the tags
def size(s): return len(html.unescape(re.sub(r'<[^>]+>', '', s)).encode('utf-16-le')) // 2
def inline(s):
    code = []; s = re.sub(r'`([^`]+)`', lambda m: code.append(m[1]) or f'\0{len(code) - 1}\0', s); s = html.escape(s)
    s = re.sub(r'\[([^\]]+)\]\((https?://[^)\s]+)\)', r'<a href="\2">\1</a>', s); s = re.sub(r'\*\*(.+?)\*\*', r'<b>\1</b>', s)
    return re.sub('\0(\\d+)\0', lambda m: f'<code>{html.escape(code[int(m[1])])}</code>', s)
def lines(md): # Telegram knows neither lists nor tables: a row becomes "first: head value, head value"
    head = None; r = []
    for l in md.strip().splitlines():
        l = l.rstrip()
        if l.startswith('|'):
            c = [x.strip() for x in l.strip('|').split('|')]
            if head is None: head = c
            elif not all(re.fullmatch(r':?-+:?', x) for x in c): r.append(inline(f'• {c[0]}：' + '，'.join(f'{h} {v}'.strip() for h, v in zip(head[1:], c[1:]))))
            continue
        head = None; m = re.match(r'#+ +(.*)', l)
        r.append(f'<b>{inline(m[1].replace("**", ""))}</b>' if m else inline(re.sub(r'^(\s*)[-*] +', r'\1• ', l)))
    return r
def post(rel):
    parts = re.split(r'(?m)^---+[ \t]*$', rel['body'].replace('\r\n', '\n')); notes = next((p for p in parts if re.search('[\u4e00-\u9fff]', p)), rel['body'])
    text = f"<b>{html.escape(re.sub(r' test (?=[0-9]+$)', ' 测试版 ', rel['name']))}</b>\n"; more = '\n\n……（完整说明见下方按钮）'
    todo = lines(notes); whole = text + '\n' + '\n'.join(todo)
    if size(whole) > LIMIT:
        whole = text
        for l in todo:
            if size(whole + '\n' + l + more) > LIMIT: break
            whole += '\n' + l
        whole = whole.rstrip() + more
    keys = [[{'text': f"下载 IPA（{a['size'] / 1e6:.0f} MB）", 'url': a['url']}] for a in rel['assets'] if a['name'].endswith('.ipa')] + [[{'text': '完整说明 / Release notes', 'url': rel['url']}]]
    return {'text': whole, 'parse_mode': 'HTML', 'link_preview_options': {'is_disabled': True}, 'reply_markup': {'inline_keyboard': keys}}
def ask(method, **args): # never prints the address: the token is in it
    q = urllib.request.Request(f"https://api.telegram.org/bot{os.environ['TELEGRAM_BOT_TOKEN']}/{method}", json.dumps(args).encode(), {'Content-Type': 'application/json'})
    try: return json.load(urllib.request.urlopen(q, timeout=60))['result']
    except urllib.error.HTTPError as e: raise SystemExit(f"Telegram refused {method}: {e.code} {json.loads(e.read() or b'{}').get('description', '')}")
    except OSError as e: raise SystemExit(f'Telegram was not reached for {method}: {e}')
def main():
    tag = sys.argv[1]; how = sys.argv[2] if len(sys.argv) > 2 else 'post'
    if not re.fullmatch(r'v[0-9]+\.[0-9]+\.[0-9]+(-test[0-9]+)?', tag) or how not in ('post', 'show', 'check'): raise SystemExit(__doc__)
    repo = os.environ.get('GITHUB_REPOSITORY', 'ZONGRUICHD-Rd/iOSmony')
    rel = json.loads(subprocess.run(['gh', 'release', 'view', tag, '-R', repo, '--json', 'name,body,url,assets'], check=True, stdout=subprocess.PIPE).stdout); p = post(rel)
    if how != 'post': print(p['text']); print(json.dumps(p['reply_markup'], ensure_ascii=False)); print(size(p['text']), 'of', LIMIT)
    if how == 'show': return
    chat = os.environ['TELEGRAM_CHAT'].strip()
    if how == 'check':
        me = ask('getMe'); m = ask('getChatMember', chat_id=chat, user_id=me['id'])
        if m['status'] != 'creator' and not m.get('can_post_messages'): raise SystemExit(f"@{me['username']} may not post in the channel: make it an administrator that may post messages")
        print(f"good: @{me['username']} may post in the channel"); return
    print('posted, message', ask('sendMessage', chat_id=chat, **p)['message_id'])
if __name__ == '__main__': sys.stdout.reconfigure(encoding='utf-8'); main()

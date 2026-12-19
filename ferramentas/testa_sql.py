# Uso: python3 testa_sql.py ../App/LogBanco.swift  (o SQL do app num SQLite de verdade)
# Roda o SQL do LogBanco.swift (o mesmo texto, tirado do arquivo) no sqlite3 do Python: as
# consultas que o app faz, com as mesmas regras. O iOS ignora erro de prepare (o log ficaria vazio
# em silêncio), então o SQL tem de estar certo aqui.
import re, sqlite3, sys, unicodedata

src = open(sys.argv[1], encoding='utf-8').read()

def lit(s):  # desfaz os escapes de string do Swift que aparecem aqui
    return s.replace('\\\\', '\x00').replace('\\"', '"').replace('\x00', '\\')

triplos = [m.group(1) for m in re.finditer(r'"""\n(.*?)\n\s*"""', src, re.S)]
roda = [lit(m.group(1)) for m in re.finditer(r'roda\("((?:[^"\\]|\\.)*)"\)', src)]
prep = [lit(m.group(1)) for m in re.finditer(r'(?:prepara|numero)\(\s*\n?\s*"((?:[^"\\]|\\.)*)"', src)]
campos = lit(re.search(r'static let campos = "((?:[^"\\]|\\.)*)"', src).group(1))
ordem = lit(re.search(r'static let ordem = "((?:[^"\\]|\\.)*)"', src).group(1))
cond_dia = lit(re.search(r'Self\.campos \+ "((?:[^"\\]|\\.)*)" \+ filtro\(cats\) \+ Self\.ordem\)', src).group(1))
cond_busca = lit(re.search(r'Self\.campos \+ "((?:[^"\\]|\\.)*)" \+ filtro\(cats\) \+ Self\.ordem \+ "((?:[^"\\]|\\.)*)"\)', src).group(1))
lim_busca = lit(re.search(r'Self\.ordem \+ "((?:[^"\\]|\\.)*)"\)', src).group(1))
print('sqlite', sqlite3.sqlite_version, '| triplos', len(triplos), '| roda', len(roda), '| prepara', len(prep))

db = sqlite3.connect(':memory:')
schema = [t for t in triplos if 'CREATE TABLE' in t]
insert = [t for t in triplos if t.lstrip().startswith('INSERT INTO log')][0]
for s in schema: db.execute(s)
for s in roda:
    if s in ('BEGIN', 'COMMIT', 'DELETE FROM log', 'DELETE FROM meta') or s.startswith('PRAGMA'): continue
    db.execute(s)
print('schema ok:', [r[0] for r in db.execute("select name from sqlite_master")])

def dobra(s):  # o folding(.caseInsensitive, .diacriticInsensitive) do Swift
    return ''.join(c for c in unicodedata.normalize('NFD', s) if not unicodedata.combining(c)).lower()

def cat(t):
    for p, c in [('[evento]', 1), ('[estado]', 2), ('[nobreak]', 3), ('[wifi]', 4), ('Wi-Fi:', 4), ('[worker]', 5), ('[ble]', 6)]:
        if t.startswith(p): return c
    if t.startswith(('[cmd]', '>', 'ok:', '[console]')): return 7
    if t.startswith(('===', '[registro]', '[hora]', '[janela]', '[atualizacao]')): return 8
    return 9

def insere(linhas):
    for (inst, num, hora, quando, up, boot, texto) in linhas:
        db.execute(insert, (inst, num, hora, quando, up, boot, cat(texto), texto, dobra(texto)))

inst = 0x5d6a7514
T = 1797700000
insere([(inst, 1, 0, T - 10, 1, 3, '=== Monitor do nobreak 1.0.2 | boot 3 (pela USB) | instancia 5d6a7514 ==='),
        (inst, 2, T, T, 11, 3, '[wifi] conectado: 10.0.0.221 (http://nobreak.local), -51 dBm'),
        (inst, 3, T + 5, T + 5, 16, 3, '[worker] 3 falhas seguidas: sem conexão (HTTP 500)'),
        (inst, 4, T + 86400, T + 86400, 50, 3, '[evento] #5 QUEDA_ENERGIA hora=1797786400 ent=206.1 bat=79.0 carga=36%'),
        (inst, 5, T + 7, T + 7, 18, 3, 'linha com 100% e under_score e barra \\ aqui')])
# conflito: a mesma linha de novo (do Worker) com hora: só ganha a hora se não tinha
insere([(inst, 1, T - 9, T - 9, 1, 3, '=== Monitor do nobreak 1.0.2 | boot 3 (pela USB) | instancia 5d6a7514 ===')])
insere([(inst, 2, T + 999, T + 999, 11, 3, 'outro texto')])
r = dict((n, (h, q, t)) for n, h, q, t in db.execute('select numero, hora, quando, texto from log'))
ok = True
def confere(c, msg):
    global ok
    print(('ok   ' if c else 'ERRO ') + msg); ok &= bool(c)
confere(r[1][:2] == (T - 9, T - 9), 'linha sem hora ganha a hora do Worker')
confere(r[2] == (T, T, '[wifi] conectado: 10.0.0.221 (http://nobreak.local), -51 dBm'), 'linha com hora não muda')
confere(db.execute('select count(*) from log').fetchone()[0] == 5, 'sem duplicar')

def dia(ini, fim, cats=None):
    f = '' if cats is None else ' AND cat IN (' + ','.join(str(c) for c in sorted(cats)) + ')'
    return [row[1] for row in db.execute(campos + cond_dia + f + ordem, (ini, fim))]
confere(dia(T - 100, T + 100) == [5, 3, 2, 1], f'dia, mais nova primeiro: {dia(T - 100, T + 100)}')
confere(dia(T - 100, T + 100, {4, 5}) == [3, 2], 'filtro por categoria (Wi-Fi e Worker)')
confere(dia(T + 86000, T + 87000) == [4], 'outro dia')

def busca(q, cats=None, limite=300):
    e = dobra(q).replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_')
    f = '' if cats is None else ' AND cat IN (' + ','.join(str(c) for c in sorted(cats)) + ')'
    return [row[1] for row in db.execute(campos + cond_busca + f + ordem + lim_busca, ('%' + e + '%', limite))]
confere(busca('CONEXAO') == [3], 'busca sem acento e sem maiúscula acha "conexão"')
confere(busca('100%') == [5] and busca('under_score') == [5] and busca('barra \\') == [5], 'busca com % _ e \\ literais')
confere(busca('%') == [4, 5] and busca('_') == [4, 5], f'só % ou _ não vira curinga: {busca("%")} {busca("_")}')
confere(busca('queda', {1}) == [4] and busca('queda', {2}) == [], 'busca com filtro de categoria')
confere(busca('nobreak', limite=1) == [2], f'limite, mais nova primeiro: {busca("nobreak", limite=1)}')

mx = [p for p in prep if 'MAX(numero)' in p][0]
confere(db.execute(mx, (inst,)).fetchone()[0] == 5 and db.execute(mx, (123,)).fetchone()[0] is None, 'maior número por placa (nenhuma = NULL, o app lê 0)')
mn = [p for p in prep if 'MIN(quando)' in p]
salva = [p for p in prep if p.startswith('INSERT INTO meta')][0]
le = [p for p in prep if p.startswith('SELECT valor FROM meta')][0]
db.execute(salva, ('worker.n', 10)); db.execute(salva, ('worker.n', 42))
confere(db.execute(le, ('worker.n',)).fetchone()[0] == 42, 'meta: grava e regrava')
viz = [p for p in prep if 'ORDER BY numero DESC LIMIT 1' in p][0]
confere(db.execute(viz, (inst, 3)).fetchone() == (T, 11, 3), 'vizinha anterior com hora (para estimar)')
confere(db.execute('select count(*) from log').fetchone()[0] == 5, 'COUNT')
plano = ' '.join(str(x) for x in db.execute('EXPLAIN QUERY PLAN ' + campos + cond_dia + ordem, (0, 1)).fetchall())
confere('log_quando' in plano, f'consulta do dia usa o índice: {plano}')
print('\n' + ('OK' if ok else 'ERRO'))
sys.exit(0 if ok else 1)

" sqla_inline.vim – SQLAlchemy-Log (echo=True) -> ausfuehrbares SQL
" Benutzung: SQL-Zeile(n) + Parameterzeile visuell markieren, dann :SQLAInline
" Braucht Vim mit +python3 (Neovim: pip install pynvim)

if !has('python3')
  finish
endif

python3 << EOF
import re, datetime, decimal, uuid

def _sqla_lit(v):
    if v is None: return "NULL"
    if isinstance(v, bool): return "TRUE" if v else "FALSE"
    if isinstance(v, (int, float, decimal.Decimal)): return str(v)
    if isinstance(v, datetime.datetime): return "'%s'" % v.isoformat(sep=' ')
    if isinstance(v, (datetime.date, datetime.time)): return "'%s'" % v.isoformat()
    if isinstance(v, (bytes, bytearray, memoryview)): return "X'%s'" % bytes(v).hex()
    if isinstance(v, (list, tuple)): return "(" + ", ".join(_sqla_lit(x) for x in v) + ")"
    return "'" + str(v).replace("'", "''") + "'"

_SQLA_NS = {"datetime": datetime, "Decimal": decimal.Decimal, "UUID": uuid.UUID,
            "date": datetime.date, "time": datetime.time, "__builtins__": {}}

def sqla_inline(lines):
    strip = lambda l: re.sub(r'^.*?(sqlalchemy\.engine\.\w+[\s:]|\s(DEBUG|INFO)\s+SQL\s)', '', l)
    lines = [strip(l) for l in lines if l.strip()]
    # Format "SQL ... | {params}" in einer Zeile: Parameter abtrennen
    m = re.search(r'^(.*)\s\|\s([\[{(].*)$', lines[-1])
    if m:
        lines[-1:] = [m.group(1), m.group(2)]
    # letzte Zeile = Parameter, ohne "[generated in ...]" / "[cached since ...]"
    params_line = re.sub(r'^\[[^\]]*\]\s*', '', lines[-1]).strip()
    sql = "\n".join(lines[:-1])
    p = eval(params_line, _SQLA_NS)   # nur fuer eigene Logs gedacht
    if isinstance(p, list): p = p[0]  # executemany: erster Parametersatz
    if isinstance(p, dict):           # %(name)s  bzw.  :name
        sql = re.sub(r'%\((\w+)\)s', lambda m: _sqla_lit(p[m.group(1)]), sql)
        sql = re.sub(r'(?<![:\w]):(\w+)',
                     lambda m: _sqla_lit(p[m.group(1)]) if m.group(1) in p else m.group(0), sql)
    else:                             # ?  %s  $1
        if not isinstance(p, tuple): p = (p,)
        it = iter(p)
        sql = re.sub(r'\$(\d+)', lambda m: _sqla_lit(p[int(m.group(1)) - 1]), sql)
        sql = re.sub(r'\?|%s', lambda m: _sqla_lit(next(it)), sql)
    return (sql.rstrip() + ";").split("\n")
EOF

function! s:SQLAInline() range
python3 << EOF
import vim
_b = vim.current.buffer
_s, _e = int(vim.eval("a:firstline")) - 1, int(vim.eval("a:lastline"))
_b[_s:_e] = sqla_inline(_b[_s:_e])
EOF
endfunction

command! -range SQLAInline <line1>,<line2>call s:SQLAInline()

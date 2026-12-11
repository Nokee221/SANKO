import db
def fresh(name):
    srv = db.server(name)
    c = db.connect(srv); db.init(c)
    for f in db.migrations(): db.run_file(c, f)
    return srv, c

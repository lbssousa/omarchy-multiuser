# A fake greetd for the greeter test (tests/sh/greeter-greetd.test.sh): speaks
# greetd's IPC (native-endian u32 length + JSON) on $1, accepts only user $2
# with password $3, and prints each request. It answers every cancel_session, as
# greetd does, and starts a session only once its password was accepted.
import json, os, socket, struct, sys
path, good_user, good_pw = sys.argv[1:4]
try: os.unlink(path)
except FileNotFoundError: pass
srv = socket.socket(socket.AF_UNIX); srv.bind(path); srv.listen(1)
conn, _ = srv.accept()
def recv():
    hdr = conn.recv(4, socket.MSG_WAITALL)
    if len(hdr) < 4: return None
    n = struct.unpack("=I", hdr)[0]
    return json.loads(conn.recv(n, socket.MSG_WAITALL))
def send(obj):
    data = json.dumps(obj).encode(); conn.sendall(struct.pack("=I", len(data)) + data)
user = None
accepted = False
while (req := recv()) is not None:
    t = req["type"]
    print("REQ", t, req.get("username", ""), flush=True)
    if t == "create_session":
        user = req["username"]; accepted = False
        send({"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password: "})
    elif t == "post_auth_message_response":
        if user == good_user and req.get("response") == good_pw:
            accepted = True; send({"type": "success"})
        else:
            send({"type": "error", "error_type": "auth_error", "description": "nope"})
    elif t == "start_session":
        if accepted:
            print("START", user, req["cmd"], flush=True); send({"type": "success"})
        else:
            print("REFUSED", user, flush=True)
            send({"type": "error", "error_type": "error", "description": "session is not ready"})
    elif t == "cancel_session":
        user = None; accepted = False; send({"type": "success"})

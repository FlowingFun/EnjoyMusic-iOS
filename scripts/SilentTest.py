from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import re,time
# Blank MPEG frames with zeroed side information and no spectral coefficients.
data=(bytes.fromhex("fffb9000")+bytes(413))*1200
class Handler(BaseHTTPRequestHandler):
    cut=True
    def do_GET(self):
        m=re.fullmatch("bytes=([0-9]+)-([0-9]*)",self.headers["Range"])
        start=int(m[1]); end=int(m[2] or len(data)-1)
        print("range",start,end,flush=True)
        self.send_response(206)
        self.send_header("Content-Range",f"bytes {start}-{end}/{len(data)}")
        self.send_header("Content-Length",str(end-start+1))
        self.send_header("Content-Type","audio/mpeg")
        self.end_headers()
        if Handler.cut and self.path == '/fixture':
            Handler.cut=False
            self.wfile.write(data[0:48001])
            self.wfile.flush()
            time.sleep(1.2)
            return
        if self.path == "/fixture":
            assert start == 48001, start
        self.wfile.write(data[start:end+1])
ThreadingHTTPServer(("127.0.0.1",18479),Handler).serve_forever()

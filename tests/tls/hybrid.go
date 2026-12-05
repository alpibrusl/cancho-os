// hybrid.go <port> <cert.pem> <key.pem>: a TLS 1.3 server whose only group is X25519MLKEM768 (docs/tls.md, "The
// hybrid group"). Go's crypto/tls, 1.24 or later: a second implementation that has ML-KEM where the OpenSSL of
// a machine may not. A client that reaches the page agreed on the hybrid, because there is nothing else to agree on.
// Each request (read to the blank line) is answered with one fixed page, then close_notify.
package main

import (
	"bufio"
	"crypto/tls"
	"fmt"
	"net"
	"os"
)

func main() {
	cert, err := tls.LoadX509KeyPair(os.Args[2], os.Args[3])
	if err != nil {
		panic(err)
	}
	config := &tls.Config{
		Certificates:     []tls.Certificate{cert},
		MinVersion:       tls.VersionTLS13,
		CurvePreferences: []tls.CurveID{tls.CurveID(0x11EC)},
	}
	ln, err := tls.Listen("tcp", "127.0.0.1:"+os.Args[1], config)
	if err != nil {
		panic(err)
	}
	for {
		conn, err := ln.Accept()
		if err != nil {
			continue
		}
		go func(c net.Conn) {
			defer c.Close()
			r := bufio.NewReader(c)
			for {
				line, err := r.ReadString('\n')
				if err != nil {
					return
				}
				if line == "\r\n" || line == "\n" {
					break
				}
			}
			fmt.Fprint(c, "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nagreed on X25519MLKEM768, the only group this server has\n")
		}(conn)
	}
}

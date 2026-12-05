// hybrid.go <port> <cert.pem> <key.pem> [address] [x25519]: a TLS 1.3 server whose only group is X25519MLKEM768
// (docs/tls.md, "The hybrid group"). It listens on 127.0.0.1 unless an address is given (0.0.0.0 for a real board on
// the network); with `x25519` its only group is X25519 instead, for the times to be compared. Go's crypto/tls, 1.24 or later: a second implementation that has ML-KEM where the OpenSSL of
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
	address, group, page := "127.0.0.1", tls.CurveID(0x11EC), "X25519MLKEM768"
	if len(os.Args) > 4 {
		address = os.Args[4]
	}
	if len(os.Args) > 5 && os.Args[5] == "x25519" {
		group, page = tls.X25519, "X25519"
	}
	config := &tls.Config{
		Certificates:     []tls.Certificate{cert},
		MinVersion:       tls.VersionTLS13,
		CurvePreferences: []tls.CurveID{group},
	}
	ln, err := tls.Listen("tcp", address+":"+os.Args[1], config)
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
			fmt.Fprint(c, "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nagreed on "+page+", the only group this server has\n")
		}(conn)
	}
}

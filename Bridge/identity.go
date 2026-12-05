package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"time"
)

type identityFile struct {
	Host            string
	Root, Leaf, Key []byte
}

func atomicWrite(path string, data []byte) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".desklink-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}

func createIdentity(host string) (identityFile, error) {
	var ident identityFile
	rootKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return ident, err
	}
	leafKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return ident, err
	}
	now := time.Now()
	root := x509.Certificate{Subject: pkix.Name{CommonName: "DeskLink for " + host}, IsCA: true, BasicConstraintsValid: true, MaxPathLenZero: true, KeyUsage: x509.KeyUsageCertSign, NotBefore: now.Add(-10 * time.Minute), NotAfter: now.AddDate(1, 0, 0), PermittedDNSDomainsCritical: true, PermittedDNSDomains: []string{host}}
	leaf := x509.Certificate{Subject: pkix.Name{CommonName: host}, DNSNames: []string{host}, NotBefore: root.NotBefore, NotAfter: root.NotAfter, KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, BasicConstraintsValid: true}
	for _, cert := range []*x509.Certificate{&root, &leaf} {
		cert.SerialNumber, err = rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 128))
		if err != nil {
			return ident, err
		}
	}
	ident.Host = host
	ident.Root, err = x509.CreateCertificate(rand.Reader, &root, &root, &rootKey.PublicKey, rootKey)
	if err != nil {
		return ident, err
	}
	ident.Leaf, err = x509.CreateCertificate(rand.Reader, &leaf, &root, &leafKey.PublicKey, rootKey)
	if err != nil {
		return ident, err
	}
	// Only the server leaf key is retained. The root cannot sign more certificates after setup.
	ident.Key, err = x509.MarshalPKCS8PrivateKey(leafKey)
	return ident, err
}

func identity(dir, host string) (tls.Certificate, error) {
	var ident identityFile
	var empty tls.Certificate
	if err := os.MkdirAll(dir, 0700); err != nil {
		return empty, err
	}
	path := filepath.Join(dir, "identity.json")
	data, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return empty, err
	}
	if err == nil {
		if err = json.Unmarshal(data, &ident); err != nil {
			return empty, err
		}
	}
	cert, _ := x509.ParseCertificate(ident.Leaf)
	if cert == nil || ident.Host != host || time.Now().Add(time.Hour).After(cert.NotAfter) {
		ident, err = createIdentity(host)
		if err != nil {
			return empty, err
		}
		data, err = json.Marshal(ident)
		if err != nil {
			return empty, err
		}
		if err = atomicWrite(path, data); err != nil {
			return empty, err
		}
	}
	if err = atomicWrite(filepath.Join(dir, "DeskLink.cer"), ident.Root); err != nil {
		return empty, err
	}
	return tls.X509KeyPair(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: ident.Leaf}), pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: ident.Key}))
}

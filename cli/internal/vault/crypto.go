package vault

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"errors"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

var embeddedSalt = []byte{
	0x57, 0x69, 0x6e, 0x65, 0x67, 0x75, 0x61, 0x72,
	0x64, 0x2d, 0x56, 0x61, 0x75, 0x6c, 0x74, 0x2d,
	0x32, 0x30, 0x32, 0x36, 0x2d, 0x42, 0x6c, 0x75,
	0x65, 0x77, 0x69, 0x6e, 0x65, 0x21, 0x23, 0x24,
}

func machineSeed() []byte {
	host, _ := os.Hostname()
	hwID := readHardwareUUID()
	return []byte(strings.Join([]string{host, runtime.GOOS, runtime.GOARCH, hwID}, "|"))
}

func readHardwareUUID() string {
	candidates := []string{
		"/etc/machine-id",
		"/var/lib/dbus/machine-id",
	}
	for _, p := range candidates {
		if data, err := os.ReadFile(p); err == nil {
			if s := strings.TrimSpace(string(data)); s != "" {
				return s
			}
		}
	}
	if home, err := os.UserHomeDir(); err == nil {
		return filepath.Base(home)
	}
	return "default-hw"
}

// hkdfSHA256 derives a 32-byte key using RFC 5869 HKDF-SHA256.
func hkdfSHA256(ikm, salt, info []byte) []byte {
	prkMac := hmac.New(sha256.New, salt)
	prkMac.Write(ikm)
	prk := prkMac.Sum(nil)

	tMac := hmac.New(sha256.New, prk)
	tMac.Write(info)
	tMac.Write([]byte{0x01})
	return tMac.Sum(nil)[:32]
}

func deriveVaultKey(purpose string) []byte {
	return hkdfSHA256(machineSeed(), embeddedSalt, []byte("wineguard-vault:"+purpose))
}

func Encrypt(purpose string, plaintext []byte) ([]byte, error) {
	key := deriveVaultKey(purpose)
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return nil, err
	}
	ciphertext := gcm.Seal(nonce, nonce, plaintext, []byte(purpose))
	return ciphertext, nil
}

func Decrypt(purpose string, data []byte) ([]byte, error) {
	key := deriveVaultKey(purpose)
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	ns := gcm.NonceSize()
	if len(data) < ns {
		return nil, errors.New("vault data corrupted or truncated")
	}
	nonce, ciphertext := data[:ns], data[ns:]
	return gcm.Open(nil, nonce, ciphertext, []byte(purpose))
}

func WriteEncryptedFile(path, purpose string, plaintext []byte, perm os.FileMode) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	enc, err := Encrypt(purpose, plaintext)
	if err != nil {
		return err
	}
	return os.WriteFile(path, enc, perm)
}

func ReadEncryptedFile(path, purpose string) ([]byte, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return Decrypt(purpose, raw)
}

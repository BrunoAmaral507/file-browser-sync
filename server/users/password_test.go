package users

import "testing"

// A plain FB_PASSWORD used to be stored as if it were the hash: the login
// then never worked and nothing was logged.
func TestHashIfPlainHashesPlainAndKeepsHash(t *testing.T) {
	hashed, err := HashIfPlain("uma-senha-boa", 8)
	if err != nil {
		t.Fatalf("hashing a plain password: %v", err)
	}
	if hashed == "uma-senha-boa" {
		t.Fatal("plain password was stored as-is")
	}
	if !CheckPwd("uma-senha-boa", hashed) {
		t.Fatal("the hash does not match the password it came from")
	}

	again, err := HashIfPlain(hashed, 8)
	if err != nil {
		t.Fatalf("passing a hash through: %v", err)
	}
	if again != hashed {
		t.Fatal("an existing bcrypt hash was hashed a second time")
	}
}

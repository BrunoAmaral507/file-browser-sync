package users

// Permissions describe a user's permissions.
type Permissions struct {
	Admin    bool `json:"admin"`
	Execute  bool `json:"execute"`
	Create   bool `json:"create"`
	Rename   bool `json:"rename"`
	Modify   bool `json:"modify"`
	Delete   bool `json:"delete"`
	Share    bool `json:"share"`
	Download bool `json:"download"`
	// CreateGroups: may create groups (Minha conta → Grupos) to share with
	// several people at once. Off unless the admin turns it on; an admin
	// always may.
	CreateGroups bool `json:"createGroups"`
}

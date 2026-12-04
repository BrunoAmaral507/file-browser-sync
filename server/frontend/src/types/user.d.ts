interface IUser {
  id: number;
  username: string;
  password: string;
  scope: string;
  locale: string;
  // "" is Automático (follow the browser); see utils/theme.ts.
  theme: UserTheme;
  perm: Permissions;
  commands: string[];
  rules: IRule[];
  lockPassword: boolean;
  hideDotfiles: boolean;
  singleClick: boolean;
  redirectAfterCopyMove: boolean;
  dateFormat: boolean;
  viewMode: ViewModeType;
  sorting?: Sorting;
  aceEditorTheme: string;
  // Storage limit in bytes, enforced server-side (quota package); 0 = none.
  quotaBytes?: number;
  // Own limits on old versions; null = the instance default (retention).
  versionRetention?: IRetentionPolicy | null;
}

// GET /api/users/{id}/usage (http/users.go userUsageResponse).
interface IUserUsage {
  usedBytes: number;
  quotaBytes: number;
}

type ViewModeType = "list" | "mosaic" | "mosaic gallery";

interface IUserForm {
  id?: number;
  username?: string;
  password?: string;
  scope?: string;
  locale?: string;
  perm?: Permissions;
  commands?: string[];
  rules?: IRule[];
  lockPassword?: boolean;
  hideDotfiles?: boolean;
  singleClick?: boolean;
  redirectAfterCopyMove?: boolean;
  dateFormat?: boolean;
  quotaBytes?: number;
  versionRetention?: IRetentionPolicy | null;
}

interface Permissions {
  admin: boolean;
  copy: boolean;
  create: boolean;
  delete: boolean;
  download: boolean;
  execute: boolean;
  modify: boolean;
  move: boolean;
  rename: boolean;
  share: boolean;
  shell: boolean;
  createGroups: boolean;
  upload: boolean;
}

interface Sorting {
  by: string;
  asc: boolean;
}

interface IRule {
  allow: boolean;
  path: string;
  regex: boolean;
  regexp: IRegexp;
}

interface IRegexp {
  raw: string;
}

type UserTheme = "light" | "dark" | "";

/** Another user as shown to someone sharing: id and name only. */
interface IUserRef {
  id: number;
  username: string;
}

/** A group made by a user to share with several people at once. */
interface IGroup {
  id: number;
  name: string;
  owner: IUserRef;
  members: IUserRef[];
  /** The viewer's role: "owner" may change it, "member" may leave. */
  role: "owner" | "member";
}

/** An item someone shared with me ("Compartilhado comigo"). */
interface ISharedItem {
  id: number;
  name: string;
  isDir: boolean;
  /** "read" = Pode ver, "write" = Pode editar. */
  mode: "read" | "write";
  owner: IUserRef;
  /** The group it came through, when not shared with me directly. */
  via?: string;
}

/** Who has access to an item of mine. */
interface IGrant {
  id: number;
  path: string;
  isDir: boolean;
  mode: "read" | "write";
  user?: IUserRef;
  group?: { id: number; name: string };
}

/** Something shared with a group (Administração → Grupos). */
interface IGroupGrant {
  id: number;
  name: string;
  path: string;
  isDir: boolean;
  mode: "read" | "write";
  owner: IUserRef;
}

/** One match of the people search (PeopleCombobox.vue). */
interface IPersonOption {
  kind: "user" | "group";
  id: number;
  name: string;
}

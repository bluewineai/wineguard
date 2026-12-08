package types

type StepID uint64
type SnapshotHash string
type Verdict string

const (
	VerdictAllow    Verdict = "ALLOW"
	VerdictWarn     Verdict = "WARN"
	VerdictEscalate Verdict = "ESCALATE"
	VerdictBlock    Verdict = "BLOCK"
)

type StepDecision string

const (
	DecisionAllowed   StepDecision = "ALLOWED"
	DecisionWarned    StepDecision = "WARNED"
	DecisionEscalated StepDecision = "ESCALATED"
	DecisionBlocked   StepDecision = "BLOCKED"
	DecisionRewound   StepDecision = "REWOUND"
)

type ToolCategory string

const (
	CategoryRead    ToolCategory = "read"
	CategoryWrite   ToolCategory = "write"
	CategoryShell   ToolCategory = "shell"
	CategoryMCP     ToolCategory = "mcp"
	CategoryNetwork ToolCategory = "network"
)

type CELRule struct {
	ID      string  `yaml:"id,omitempty" json:"id,omitempty"`
	Match   string  `yaml:"match,omitempty" json:"match,omitempty"`
	When    string  `yaml:"when,omitempty" json:"when,omitempty"`
	Action  Verdict `yaml:"action" json:"action"`
	Reason  string  `yaml:"reason,omitempty" json:"reason,omitempty"`
	Message string  `yaml:"message,omitempty" json:"message,omitempty"`
}

func (r CELRule) Expr() string {
	if r.Match != "" {
		return r.Match
	}
	return r.When
}

func (r CELRule) ReasonText() string {
	if r.Reason != "" {
		return r.Reason
	}
	return r.Message
}

type RuntimeMode string

const (
	ModeEnforce      RuntimeMode = "enforce"
	ModeMonitor      RuntimeMode = "monitor"
	ModeUnrestricted RuntimeMode = "unrestricted"
)

type PolicyConfig struct {
	Version              int               `yaml:"version,omitempty" json:"version,omitempty"`
	WorkspaceID          string            `yaml:"workspace_id,omitempty" json:"workspace_id,omitempty"`
	WorkspaceSlug        string            `yaml:"workspace_slug,omitempty" json:"workspace_slug,omitempty"`
	Mode                 RuntimeMode       `yaml:"mode" json:"mode"`
	AutoCheckpoint       bool              `yaml:"auto_checkpoint,omitempty" json:"auto_checkpoint,omitempty"`
	ConfirmTimeout       string            `yaml:"confirm_timeout,omitempty" json:"confirm_timeout,omitempty"`
	EscalationTimeoutSec int               `yaml:"escalation_timeout_sec,omitempty" json:"escalation_timeout_sec,omitempty"`
	OnTimeout            string            `yaml:"on_timeout,omitempty" json:"on_timeout,omitempty"` // "deny" | "allow"
	Ignore               []string          `yaml:"ignore,omitempty" json:"ignore,omitempty"`
	Aliases              map[string]string `yaml:"aliases,omitempty" json:"aliases,omitempty"`
	Rules                []CELRule         `yaml:"rules" json:"rules"`
	LegacyPolicies       []CELRule         `yaml:"policies,omitempty" json:"policies,omitempty"`
}

type SignalContext struct {
	ToolName     string       `json:"tool_name"`
	ToolCategory ToolCategory `json:"tool_category"`

	FileRelPath          string `json:"file_rel_path"`
	FileAbsPath          string `json:"file_abs_path"`
	FileOutsideWorkspace bool   `json:"file_outside_workspace"`
	FileIsSymlink        bool   `json:"file_is_symlink"`

	DiffLinesAdded      int64 `json:"diff_lines_added"`
	DiffLinesDeleted    int64 `json:"diff_lines_deleted"`
	DiffAssertionsDelta int64 `json:"diff_assertions_delta"`

	CmdRaw    string   `json:"cmd_raw"`
	CmdTokens []string `json:"cmd_tokens"`

	SessionTainted   bool  `json:"session_tainted"`
	SessionStepCount int64 `json:"session_step_count"`
}

type PolicyResult struct {
	Verdict       Verdict `json:"verdict"`
	MatchedRuleID string  `json:"matched_rule_id,omitempty"`
	Message       string  `json:"message,omitempty"`
}

type StepRecord struct {
	StepID          StepID       `json:"step_id"`
	PrevHash        string       `json:"prev_hash,omitempty"`
	EntryHash       string       `json:"entry_hash,omitempty"`
	Timestamp       string       `json:"timestamp"`
	SnapshotHash    SnapshotHash `json:"snapshot_hash"`
	Branch          string       `json:"branch"`
	Agent           string       `json:"agent"`
	Tool            string       `json:"tool"`
	Target          string       `json:"target"`
	Decision        StepDecision `json:"decision"`
	MatchedRuleID   string       `json:"matched_rule_id,omitempty"`
	Reason          string       `json:"reason,omitempty"`
	LinesAdded    int          `json:"lines_added,omitempty"`
	LinesDeleted  int          `json:"lines_deleted,omitempty"`
}

// TelemetryEnvelope is metadata-only (zero source code or secret values).
type TelemetryEnvelope struct {
	Type            string       `json:"type"` // "step_event" | "heartbeat" | "command_ack"
	EventID         string       `json:"event_id,omitempty"`
	WorkspaceID     string       `json:"workspace_id,omitempty"`
	OrgID           string       `json:"org_id"`
	MachineID       string       `json:"machine_id"`
	SessionID       string       `json:"session_id"`
	SessionKey      string       `json:"session_key,omitempty"`
	RepoIdentifier  string       `json:"repo_identifier"`
	RepoHash        string       `json:"repo_hash"`
	RepoName        string       `json:"repo_name"`
	RepoLabel       string       `json:"repo_label,omitempty"`
	BranchName      string       `json:"branch_name"`
	Branch          string       `json:"branch,omitempty"`
	AgentName       string       `json:"agent_name"`
	StepNumber      StepID       `json:"step_number"`
	SnapshotHash    SnapshotHash `json:"snapshot_hash"`
	ToolName        string       `json:"tool_name"`
	TargetSanitized string       `json:"target_path_or_cmd"`
	Decision        StepDecision `json:"decision"`
	Verdict         string       `json:"verdict,omitempty"`
	RiskCategory    string       `json:"risk_category,omitempty"`
	MatchedRuleID   string       `json:"matched_rule_id,omitempty"`
	RuleLabel       string       `json:"rule_label,omitempty"`
	FileExt         string       `json:"file_ext,omitempty"`
	RuntimeMode     string       `json:"runtime_mode,omitempty"`
	Reason          string       `json:"reason,omitempty"`
	LinesAdded      int          `json:"lines_added"`
	LinesDeleted    int          `json:"lines_deleted"`
	LatencyMS       int          `json:"latency_ms,omitempty"`
	Signature       string       `json:"ed25519_signature"`
	Timestamp       string       `json:"created_at"`
}

type RemoteCommand struct {
	ID          string                 `json:"id"`
	WorkspaceID string                 `json:"workspace_id,omitempty"`
	OrgID       string                 `json:"org_id"`
	MachineID   string                 `json:"machine_id"`
	CommandType string                 `json:"command_type"` // SYNC_POLICY, REVOKE_MACHINE
	Payload     map[string]interface{} `json:"payload"`
}

type WorkspaceInfo struct {
	ID                     string `json:"id"`
	Name                   string `json:"name"`
	Slug                   string `json:"slug"`
	Kind                   string `json:"kind"` // "personal" | "organization"
	Role                   string `json:"role"` // "owner" | "admin" | "member"
	PlanTier               string `json:"plan_tier"`
	SeatLimit              int    `json:"seat_limit,omitempty"`
	RetentionDays          int    `json:"retention_days,omitempty"`
	EffectiveRetentionDays int    `json:"effective_retention_days,omitempty"`
	SSODomain              string `json:"sso_domain,omitempty"`
}

type DeviceCredentials struct {
	AccessToken      string          `json:"access_token"`
	OrgID            string          `json:"org_id"`
	OrgName          string          `json:"org_name,omitempty"`
	UserEmail        string          `json:"user_email,omitempty"`
	Plan             string          `json:"plan,omitempty"`
	MachineSlotUsage string          `json:"machine_slot_usage,omitempty"`
	MachineID        string          `json:"machine_id"`
	UserID           string          `json:"user_id"`
	MiddlewareURL    string          `json:"middleware_url"`
	PortalURL        string          `json:"portal_url,omitempty"`
	DevicePublicKey  string          `json:"device_public_key"`
	DevicePrivateKey string          `json:"device_private_key"`
	LicenseToken     string          `json:"license_token,omitempty"`
	LicensePubKey    string          `json:"license_pubkey,omitempty"`
	ExpiresAt        string          `json:"expires_at"`
	Workspaces       []WorkspaceInfo `json:"workspaces,omitempty"`
}

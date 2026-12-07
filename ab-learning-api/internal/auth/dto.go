package auth

// ---- Requests ----

// LoginRequest matches the `/auth/login` request body in 05-openapi.yaml.
type LoginRequest struct {
	Identifier string `json:"identifier"` // email or phone
	Password   string `json:"password"`
}

// RegisterRequest matches the `/auth/register` request body.
type RegisterRequest struct {
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
	Email     string `json:"email"`
	Phone     string `json:"phone"`
	Password  string `json:"password"`
}

// UpdateProfileRequest is the body of `PUT /me`. Only the display name is
// editable for now; email, phone and role are changed through other flows.
type UpdateProfileRequest struct {
	FirstName string `json:"first_name"`
	LastName  string `json:"last_name"`
}

// VerifyOTPRequest is the body of `POST /auth/verify-otp`.
type VerifyOTPRequest struct {
	UserID int64  `json:"user_id"`
	Code   string `json:"code"`
}

// ResendOTPRequest is the body of `POST /auth/resend-otp`.
type ResendOTPRequest struct {
	UserID int64 `json:"user_id"`
}

// ForgotPasswordRequest is the body of `POST /auth/forgot-password`.
type ForgotPasswordRequest struct {
	Email string `json:"email"`
}

// PreferencesRequest is the body of `POST /me/preferences`.
type PreferencesRequest struct {
	Interests []string `json:"interests"`
	Level     string   `json:"level"`
	Goal      string   `json:"goal"`
}

// ---- Responses ----

// UserResponse matches the `User` schema.
type UserResponse struct {
	ID        int64   `json:"id"`
	Email     string  `json:"email"`
	Role      string  `json:"role"`
	FirstName string  `json:"first_name"`
	LastName  string  `json:"last_name"`
	AvatarURL *string `json:"avatar_url"`
}

// AuthTokenResponse matches the `AuthTokenResponse` schema.
type AuthTokenResponse struct {
	AccessToken  string       `json:"access_token"`
	RefreshToken string       `json:"refresh_token"`
	User         UserResponse `json:"user"`
}

func toUserResponse(u User) UserResponse {
	avatarURL := u.AvatarURL
	return UserResponse{
		ID:        u.ID,
		Email:     u.Email,
		Role:      u.Role,
		FirstName: u.FirstName,
		LastName:  u.LastName,
		AvatarURL: &avatarURL,
	}
}

type ResetPasswordRequest struct {
	Token    string `json:"token"`
	Password string `json:"password"`
}

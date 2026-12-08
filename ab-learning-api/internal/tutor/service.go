package tutor

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"unicode/utf8"
)

const MaxMessageRunes = 1000

var ErrValidation = errors.New("validation failed")

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

type Answer struct {
	Reply          string `json:"reply"`
	ConversationID int64  `json:"conversation_id"`
	Intent         Intent `json:"intent"`
}

// Ask answers one message and stores the exchange.
func (s *Service) Ask(ctx context.Context, userID int64, message, action string) (Answer, error) {
	message = strings.TrimSpace(message)
	if message == "" || !utf8.ValidString(message) || utf8.RuneCountInString(message) > MaxMessageRunes {
		return Answer{}, fmt.Errorf("%w: message must be 1-1000 characters", ErrValidation)
	}
	intent, ok := DetectIntent(action, message)
	if !ok {
		return Answer{}, fmt.Errorf("%w: unknown action", ErrValidation)
	}
	facts, err := s.gather(ctx, userID, intent, message)
	if err != nil {
		return Answer{}, err
	}
	reply := Reply(intent, facts)
	convID, err := s.store.SaveExchange(ctx, userID, message, reply)
	if err != nil {
		return Answer{}, err
	}
	return Answer{Reply: reply, ConversationID: convID, Intent: intent}, nil
}

// gather reads only what the intent needs.
func (s *Service) gather(ctx context.Context, userID int64, intent Intent, message string) (Facts, error) {
	var f Facts
	var err error
	switch intent {
	case IntentHelp:
		f.FirstName, err = s.store.FirstName(ctx, userID)
	case IntentProgress:
		if f.InProgress, err = s.store.InProgress(ctx, userID, 3); err == nil && len(f.InProgress) == 0 {
			f.Suggested, err = s.store.Suggest(ctx, userID, 3)
		}
	case IntentQuiz:
		f.Question, err = s.store.RandomQuestion(ctx, userID)
	case IntentCareer:
		if f.Careers, err = s.store.CareerTitles(ctx, 3); err == nil {
			f.Suggested, err = s.store.Suggest(ctx, userID, 3)
		}
	default:
		f.Matches, err = s.store.SearchLessons(ctx, userID, SearchTerms(message), 5)
	}
	return f, err
}

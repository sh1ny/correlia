# Spec Delta

## ADDED Requirements

### Requirement: Correct a rejected sign-in field without clicking
After an error on either sign-in form the console SHALL leave the field named by the error focused, editable and ready for the next keystroke.

#### Scenario: Correct a local error
- **WHEN** a click or Enter submits a malformed address, a code other than six digits, or a blank or overlong setup token
- **THEN** the form sends no request, retains the entered values and associates the error with the offending field
- **AND** after the form settles, typing without clicking edits only that field, even on a repeated mistake or when the next error names another field

#### Scenario: Correct a refused code
- **WHEN** the server refuses a six-digit code on either page, immediately or after a wait
- **THEN** the same refusal message appears and typing without clicking edits only Code once the form settles

### Requirement: Inline incident references follow the sentence
The console SHALL size incident links and the opening grouping source ID like the text around them at every supported text size.

#### Scenario: Read expanded incident details
- **WHEN** a reader uses normal or enlarged text in Status, Related, To, Moved to, Also in or the grouping explanation
- **THEN** linked references and short or full inline source IDs match their sentence, including compact departure lines
- **AND** links still open the same incident, a single phone link still responds across its line, and separate links remain individually operable

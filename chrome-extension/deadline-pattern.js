const date = String.raw`(?:20\d{2}-\d{2}-\d{2}|\d{1,2}/\d{1,2}/(?:20\d{2}|\d{2})|(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s+\d{1,2},?\s+20\d{2})`;

// Keep just the issuer's label and calendar date, never the surrounding account text.
export const deadlinePattern = String.raw`\b((?:activate|enroll|add(?:\s+(?:offer|deal))?(?:\s+to\s+(?:your\s+)?card)?)\s+by|(?:activation|enrollment)\s+(?:deadline|expires(?:\s+on)?)|(?:redeem|use|purchase|shop)\s+by|valid\s+(?:through|thru|until)|(?:expires?|ends?)(?:\s+on)?|expiration\s+date)\s*[:–—-]?\s*(${date})\b`;

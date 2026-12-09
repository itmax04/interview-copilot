# Notes: API design guidelines at Severin Labs (invented)

Public APIs follow the HTTP semantics of RFC 9110: safe methods never change state, PUT and DELETE are idempotent, and unsupported methods return 405 with an Allow header. Error bodies use the problem details format from RFC 9457, with a stable machine-readable type and a human-readable detail.

Pagination is cursor-based. Offsets drift when rows are inserted, so we return an opaque cursor and a limit with a hard maximum of one hundred items. Rate limits are advertised in response headers, and clients are told to back off exponentially after a 429.

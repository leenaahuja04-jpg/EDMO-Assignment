EDMO Enrollment Intelligence Integration

Setup
1. Created the `Enrollment_Score__c` custom object and fields as described in the brief.
2. Added `Enrollment_Priority__c` picklist (Hot / Warm / Cold) to the **Contact** object.

## Solution Design 

### REST API (`EnrollmentScoreAPI`)
- Accepts a `scores[]` array for genuine bulk processing; a single SOQL fetches all matching Contacts at once rather than one per record.
- `Database.insert(list, false)` (allOrNone = false) allows partial success so a bad record doesn't abort the whole batch.
- Per-record results in the response let EDMO requeue only the failed items.
- `with sharing` enforces record-level security

### Trigger (`EnrollmentScoreTrigger` + `EnrollmentScoreTriggerHandler`)
- One-trigger-per-object pattern; the trigger body is a single dispatcher call.
- Handler is fully bulkified: Contact IDs are collected into a Set, SOQL runs once, DML runs once outside all loops.
- When multiple scores arrive in the same batch for one Contact, the one with the latest `Scored_At__c` wins before DML — no extra queries required.

### LWC (`enrollmentScoreCard`)
- `@wire` with `'$recordId'` fetches data automatically
- All three UI states are handled: loading spinner, graceful "no score" empty state, error banner.
- Priority-to-color mapping lives in a JS constant for easy extension.
- The data retrieval logic was initially suggested to be implemented via an Apex class, however this has been replaced by using Lightning Data Service (LDS) with the getRelatedListRecords wire adapter, eliminating the need for a custom server-side controller.

### Test Class (`EnrollmentScoreTests`)
- Covers positive, negative (unknown email), bulk (7 records, one unknown, one duplicate), malformed JSON, and empty-array edge cases for the API.
- Trigger tests cover all three priority tiers plus the "latest wins in batch" scenario.
- `@TestVisible` enables direct unit testing of the private `scoreToPriority` helper without exposing it publicly.
- Controller tests verify latest-score selection, the no-score null return, and the null-contactId guard.

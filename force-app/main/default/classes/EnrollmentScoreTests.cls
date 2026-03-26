@IsTest
private class EnrollmentScoreTests {

    private static Contact makeContact(String firstName, String email) {
        Contact c = new Contact(FirstName = firstName, LastName = 'Tester', Email = email);
        insert c;
        return c;
    }

    private static String buildPayload(List<Map<String, Object>> scores) {
        List<String> scoreJsons = new List<String>();
        for (Map<String, Object> s : scores) {
            scoreJsons.add(JSON.serialize(s));
        }
        return '{"scores":[' + String.join(scoreJsons, ',') + ']}';
    }

    private static RestResponse callEndpoint(String body) {
        RestRequest req = new RestRequest();
        req.requestURI  = '/services/apexrest/enrollment-scores/';
        req.httpMethod  = 'POST';
        req.requestBody = Blob.valueOf(body);

        RestResponse res = new RestResponse();
        RestContext.request  = req;
        RestContext.response = res;

        EnrollmentScoreAPI.ingestScores();
        return res;
    }

	//REST API tests
    @IsTest
    static void testAPI_PositiveCase() {
        Contact c = makeContact('Jane', 'jane.positive@test.com');

        String body = buildPayload(new List<Map<String, Object>>{
            new Map<String, Object>{
                'contactEmail'      => 'jane.positive@test.com',
                'score'             => 85,
                'recommendedAction' => 'Schedule Call',
                'sourceSystem'      => 'EDMO Bot v2',
                'scoredAt'          => '2026-03-10T10:30:00Z'
            }
        });

        Test.startTest();
        RestResponse res = callEndpoint(body);
        Test.stopTest();

        EnrollmentScoreAPI.BatchResponse resp =
            (EnrollmentScoreAPI.BatchResponse) JSON.deserialize(
                JSON.serialize(RestContext.response), EnrollmentScoreAPI.BatchResponse.class);

        // Verify HTTP 200 and counts
        System.assertEquals(200, res.statusCode, 'Expected HTTP 200 for valid request');

        List<Enrollment_Score__c> created = [
            SELECT Id, Score__c, Contact__c FROM Enrollment_Score__c WHERE Contact__c = :c.Id
        ];
        System.assertEquals(1, created.size(), 'One Enrollment_Score__c should be created');
        System.assertEquals(85, (Integer) created[0].Score__c, 'Score should be 85');
    }

    @IsTest
    static void testAPI_NegativeCase_EmailNotFound() {
        String body = buildPayload(new List<Map<String, Object>>{
            new Map<String, Object>{
                'contactEmail'      => 'nobody@nonexistent.com',
                'score'             => 50,
                'recommendedAction' => 'Send Info Pack',
                'sourceSystem'      => 'EDMO Bot v2',
                'scoredAt'          => '2026-03-10T10:30:00Z'
            }
        });

        Test.startTest();
        RestResponse res = callEndpoint(body);
        Test.stopTest();

        // No records should be created
        List<Enrollment_Score__c> scores = [SELECT Id FROM Enrollment_Score__c];
        System.assertEquals(0, scores.size(), 'No score records should be created for unknown email');

        // Should still return a response (not a 500)
        System.assert(res.statusCode != null, 'Response status code must be set');
    }

    @IsTest
    static void testAPI_BulkCase_FivePlusRecords() {
        // Create 7 Contacts
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 7; i++) {
            contacts.add(new Contact(
                FirstName = 'Bulk' + i, LastName = 'Test', Email = 'bulk' + i + '@test.com'
            ));
        }
        insert contacts;

        List<Map<String, Object>> scorePayloads = new List<Map<String, Object>>();
        // 5 valid + 1 unknown email + 1 duplicate valid (same contact twice)
        for (Integer i = 0; i < 5; i++) {
            scorePayloads.add(new Map<String, Object>{
                'contactEmail'      => 'bulk' + i + '@test.com',
                'score'             => 50 + i * 5,
                'recommendedAction' => 'Send Info Pack',
                'sourceSystem'      => 'EDMO Bot v2',
                'scoredAt'          => '2026-03-10T10:30:0' + i + 'Z'
            });
        }
        // Extra unknown
        scorePayloads.add(new Map<String, Object>{
            'contactEmail'      => 'unknown@nobody.com',
            'score'             => 60,
            'recommendedAction' => 'Send Info Pack',
            'sourceSystem'      => 'EDMO',
            'scoredAt'          => '2026-03-10T10:30:00Z'
        });
        // Duplicate of bulk0
        scorePayloads.add(new Map<String, Object>{
            'contactEmail'      => 'bulk0@test.com',
            'score'             => 90,
            'recommendedAction' => 'Mark Hot Lead',
            'sourceSystem'      => 'EDMO Bot v2',
            'scoredAt'          => '2026-03-10T11:00:00Z'
        });

        String body = buildPayload(scorePayloads);

        Test.startTest();
        callEndpoint(body);
        Test.stopTest();

        // 5 valid first-time + 1 duplicate = 6 records inserted (duplicate contact gets second score)
        Integer created = [SELECT COUNT() FROM Enrollment_Score__c];
        System.assertEquals(6, created, 'Expected 6 score records: 5 unique + 1 duplicate contact');
    }

    @IsTest
    static void testAPI_InvalidJson() {
        RestRequest req   = new RestRequest();
        req.requestURI    = '/services/apexrest/enrollment-scores/';
        req.httpMethod    = 'POST';
        req.requestBody   = Blob.valueOf('NOT VALID JSON {{');
        RestContext.request  = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        EnrollmentScoreAPI.ingestScores();
        Test.stopTest();

        System.assertEquals(400, RestContext.response.statusCode,
            'Malformed JSON should return HTTP 400');
    }

    @IsTest
    static void testAPI_EmptyScoresArray() {
        RestRequest req   = new RestRequest();
        req.requestURI    = '/services/apexrest/enrollment-scores/';
        req.httpMethod    = 'POST';
        req.requestBody   = Blob.valueOf('{"scores":[]}');
        RestContext.request  = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        EnrollmentScoreAPI.ingestScores();
        Test.stopTest();

        System.assertEquals(400, RestContext.response.statusCode,
            'Empty scores array should return HTTP 400');
    }

    // Task 2 — Trigger / Handler tests
    @IsTest
    static void testTrigger_HotPriority() {
        Contact c = makeContact('Hot', 'hot@trigger.com');

        Test.startTest();
        insert new Enrollment_Score__c(
            Contact__c            = c.Id,
            Score__c              = 80,
            Recommended_Action__c = 'Mark Hot Lead',
            Source_System__c      = 'EDMO',
            Scored_At__c          = System.now()
        );
        Test.stopTest();

        Contact updated = [SELECT Enrollment_Priority__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Hot', updated.Enrollment_Priority__c,
            'Score 80 should set priority to Hot');
    }

    @IsTest
    static void testTrigger_WarmPriority() {
        Contact c = makeContact('Warm', 'warm@trigger.com');

        Test.startTest();
        insert new Enrollment_Score__c(
            Contact__c            = c.Id,
            Score__c              = 55,
            Recommended_Action__c = 'Send Info Pack',
            Source_System__c      = 'EDMO',
            Scored_At__c          = System.now()
        );
        Test.stopTest();

        Contact updated = [SELECT Enrollment_Priority__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Warm', updated.Enrollment_Priority__c,
            'Score 55 should set priority to Warm');
    }

    @IsTest
    static void testTrigger_ColdPriority() {
        Contact c = makeContact('Cold', 'cold@trigger.com');

        Test.startTest();
        insert new Enrollment_Score__c(
            Contact__c            = c.Id,
            Score__c              = 20,
            Recommended_Action__c = 'Send Info Pack',
            Source_System__c      = 'EDMO',
            Scored_At__c          = System.now()
        );
        Test.stopTest();

        Contact updated = [SELECT Enrollment_Priority__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Cold', updated.Enrollment_Priority__c,
            'Score 20 should set priority to Cold');
    }

    @IsTest
    static void testTrigger_LatestScoreWinsInBatch() {
        Contact c = makeContact('BatchWin', 'batchwin@trigger.com');

        DateTime earlier = DateTime.newInstance(2026, 1, 1, 10, 0, 0);
        DateTime later   = DateTime.newInstance(2026, 1, 1, 12, 0, 0);

        // Two scores for the same contact in one batch; later one is 'Hot'
        List<Enrollment_Score__c> batch = new List<Enrollment_Score__c>{
            new Enrollment_Score__c(
                Contact__c = c.Id, Score__c = 20,
                Recommended_Action__c = 'Send Info Pack',
                Source_System__c = 'EDMO', Scored_At__c = earlier
            ),
            new Enrollment_Score__c(
                Contact__c = c.Id, Score__c = 90,
                Recommended_Action__c = 'Mark Hot Lead',
                Source_System__c = 'EDMO', Scored_At__c = later
            )
        };

        Test.startTest();
        insert batch;
        Test.stopTest();

        Contact updated = [SELECT Enrollment_Priority__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Hot', updated.Enrollment_Priority__c,
            'Latest score (90, later timestamp) should set priority to Hot');
    }

    @IsTest
    static void testHandler_ScoreToPriority_Boundaries() {
        // Direct unit tests on the private helper using @TestVisible
        System.assertEquals('Hot',  EnrollmentScoreTriggerHandler.scoreToPriority(100));
        System.assertEquals('Hot',  EnrollmentScoreTriggerHandler.scoreToPriority(75));
        System.assertEquals('Warm', EnrollmentScoreTriggerHandler.scoreToPriority(74));
        System.assertEquals('Warm', EnrollmentScoreTriggerHandler.scoreToPriority(40));
        System.assertEquals('Cold', EnrollmentScoreTriggerHandler.scoreToPriority(39));
        System.assertEquals('Cold', EnrollmentScoreTriggerHandler.scoreToPriority(0));
        System.assertEquals('Cold', EnrollmentScoreTriggerHandler.scoreToPriority(null));
    }

    // EnrollmentScoreCardController tests
    @IsTest
    static void testController_GetLatestScore_HappyPath() {
        Contact c = makeContact('Ctrl', 'ctrl@test.com');

        insert new Enrollment_Score__c(
            Contact__c            = c.Id,
            Score__c              = 78,
            Recommended_Action__c = 'Assign Counselor',
            Source_System__c      = 'EDMO Bot v2',
            Scored_At__c          = System.now()
        );

        Test.startTest();
        EnrollmentScoreCardController.EnrollmentScoreDTO dto =
            EnrollmentScoreCardController.getLatestScore(c.Id);
        Test.stopTest();

        System.assertNotEquals(null, dto, 'DTO should not be null for contact with a score');
        System.assertEquals(78,  (Integer) dto.score,  'Score should be 78');
        System.assertEquals('Hot', dto.priority,        'Priority should be Hot for score 78');
        System.assertEquals('Assign Counselor', dto.recommendedAction, 'Action mismatch');
    }

    @IsTest
    static void testController_GetLatestScore_ReturnsLatestOnly() {
        Contact c = makeContact('Latest', 'latest@test.com');

        DateTime older = DateTime.newInstance(2025, 6, 1, 0, 0, 0);
        DateTime newer = DateTime.newInstance(2026, 1, 1, 0, 0, 0);

        insert new List<Enrollment_Score__c>{
            new Enrollment_Score__c(
                Contact__c = c.Id, Score__c = 10,
                Recommended_Action__c = 'Send Info Pack',
                Source_System__c = 'EDMO', Scored_At__c = older
            ),
            new Enrollment_Score__c(
                Contact__c = c.Id, Score__c = 95,
                Recommended_Action__c = 'Mark Hot Lead',
                Source_System__c = 'EDMO', Scored_At__c = newer
            )
        };

        Test.startTest();
        EnrollmentScoreCardController.EnrollmentScoreDTO dto =
            EnrollmentScoreCardController.getLatestScore(c.Id);
        Test.stopTest();

        System.assertEquals(95, (Integer) dto.score, 'Should return the most recent score (95)');
    }

    @IsTest
    static void testController_GetLatestScore_NoScore() {
        Contact c = makeContact('NoScore', 'noscore@test.com');

        Test.startTest();
        EnrollmentScoreCardController.EnrollmentScoreDTO dto =
            EnrollmentScoreCardController.getLatestScore(c.Id);
        Test.stopTest();

        System.assertEquals(null, dto, 'DTO should be null when no score exists');
    }

    @IsTest
    static void testController_GetLatestScore_NullContactId() {
        Test.startTest();
        try {
            EnrollmentScoreCardController.getLatestScore(null);
            System.assert(false, 'Expected AuraHandledException for null contactId');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null, 'Exception message should not be null');
        }
        Test.stopTest();
    }
}
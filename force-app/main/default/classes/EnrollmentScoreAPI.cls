@RestResource(urlMapping='/enrollment-scores/*')
global with sharing class EnrollmentScoreAPI {

    global class ScorePayload {
        global String contactEmail;
        global Integer score;
        global String recommendedAction;
        global String sourceSystem;
        global String scoredAt;           
    }

    global class BatchRequest {
        global List<ScorePayload> scores;
    }

    global class RecordResult {
        global String contactEmail;
        global Boolean success;
        global String message;
        global String enrollmentScoreId;

        global RecordResult(String email, Boolean ok, String msg, String recId) {
            this.contactEmail = email;
            this.success = ok;
            this.message = msg;
            this.enrollmentScoreId = recId;
        }
    }

    global class BatchResponse {
        global Integer totalReceived;
        global Integer successCount;
        global Integer errorCount;
        global List<RecordResult> results;
    }

    // Endpoint

    @HttpPost
    global static BatchResponse ingestScores() {
        RestRequest  req  = RestContext.request;
        RestResponse res  = RestContext.response;

        BatchResponse batchResp = new BatchResponse();
        batchResp.results = new List<RecordResult>();

        BatchRequest payload;
        try{
            payload = (BatchRequest) JSON.deserialize(req.requestBody.toString(), BatchRequest.class);
        }catch(Exception e) {
            res.statusCode = 400;
            batchResp.totalReceived = 0;
            batchResp.successCount = 0;
            batchResp.errorCount = 0;
            batchResp.results.add(new RecordResult(null, false, 'Invalid JSON payload: ' + e.getMessage(), null));
            return batchResp;
        }

        if (payload == null || payload.scores == null || payload.scores.isEmpty()) {
            res.statusCode = 400;
            batchResp.totalReceived = 0;
            batchResp.successCount = 0;
            batchResp.errorCount = 1;
            batchResp.results.add(new RecordResult(null, false, '"scores" array is required and must not be empty.', null));
            return batchResp;
        }

        batchResp.totalReceived = payload.scores.size();

        //Collect unique emails
        Set<String> emailSet = new Set<String>();
        for (ScorePayload sp : payload.scores) {
            if (String.isNotBlank(sp.contactEmail)) {
                emailSet.add(sp.contactEmail.toLowerCase());
            }
        }

        Map<String, Id> emailToContactId = new Map<String, Id>();
        for(Contact con : [SELECT Id, Email FROM Contact WHERE  Email IN :emailSet]) {
            emailToContactId.put(con.Email.toLowerCase(), con.Id);
        }

        //Build records for matched contacts
        List<Enrollment_Score__c> listEnrollementScoresToCreate   = new List<Enrollment_Score__c>();
        //parallel list keeps index alignment with to create
        List<ScorePayload> matchedPayloads = new List<ScorePayload>();
        List<RecordResult> errorResults = new List<RecordResult>();

        for(ScorePayload sp : payload.scores) {
            
            if(String.isBlank(sp.contactEmail)) {
                errorResults.add(new RecordResult(sp.contactEmail, false, 'contactEmail is required.', null));
                continue;
            }

            String emailKey = sp.contactEmail.toLowerCase();
            if (!emailToContactId.containsKey(emailKey)) {
                errorResults.add(new RecordResult(sp.contactEmail, false, 'No Contact found with email: ' + sp.contactEmail, null));
                continue;
            }

            DateTime scoredAt;
            try{
                scoredAt = (DateTime) JSON.deserialize('"' + sp.scoredAt + '"', DateTime.class);
            }catch (Exception e) {
                scoredAt = System.now();
            }

            Enrollment_Score__c rec = new Enrollment_Score__c(
                Contact__c = emailToContactId.get(emailKey),
                Score__c = sp.score,
                Recommended_Action__c = sp.recommendedAction,
                Source_System__c = sp.sourceSystem,
                Scored_At__c = scoredAt
            );
            listEnrollementScoresToCreate.add(rec);
            matchedPayloads.add(sp);
        }

        //Bulk insert with partial-success handling
        Integer successCount = 0;
        if (!listEnrollementScoresToCreate.isEmpty()) {
            Database.SaveResult[] saveResults = Database.insert(listEnrollementScoresToCreate, false); // allOrNone = false
            for (Integer i = 0; i < saveResults.size(); i++) {
                Database.SaveResult sr = saveResults[i];
                ScorePayload sp = matchedPayloads[i];
                if(sr.isSuccess()){
                    successCount++;
                    batchResp.results.add(new RecordResult(sp.contactEmail, true, 'Enrollment score created successfully.', sr.getId()));
                }else{
                    String errMsg = sr.getErrors()[0].getMessage();
                    batchResp.results.add(new RecordResult(sp.contactEmail, false, 'DML error: ' + errMsg, null));
                }
            }
        }

        batchResp.results.addAll(errorResults);
        batchResp.successCount = successCount;
        batchResp.errorCount = batchResp.totalReceived - successCount;
        res.statusCode = (successCount > 0) ? 200 : 422;
        return batchResp;
    }
}
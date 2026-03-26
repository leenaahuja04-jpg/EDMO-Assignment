public with sharing class EnrollmentScoreCardController {

    public class EnrollmentScoreDTO {
        @AuraEnabled public Decimal  score;
        @AuraEnabled public String   recommendedAction;
        @AuraEnabled public String   sourceSystem;
        @AuraEnabled public DateTime scoredAt;
        @AuraEnabled public String   priority;   // Hot | Warm | Cold — derived
    }

    @AuraEnabled(cacheable=true)
    public static EnrollmentScoreDTO getLatestScore(Id contactId) {
        if (contactId == null) {
            throw new AuraHandledException('contactId is required.');
        }

        // Strip inaccessible fields before returning to the component
        SObjectAccessDecision decision = Security.stripInaccessible(
            AccessType.READABLE,
            [
                SELECT Score__c, Recommended_Action__c, Source_System__c, Scored_At__c
                FROM   Enrollment_Score__c
                WHERE  Contact__c = :contactId
                WITH   SECURITY_ENFORCED
                ORDER  BY Scored_At__c DESC NULLS LAST
                LIMIT  1
            ]
        );

        List<Enrollment_Score__c> records =
            (List<Enrollment_Score__c>) decision.getRecords();

        if (records.isEmpty()) { return null; }

        Enrollment_Score__c latest = records[0];
        EnrollmentScoreDTO  dto    = new EnrollmentScoreDTO();
        dto.score             = latest.Score__c;
        dto.recommendedAction = latest.Recommended_Action__c;
        dto.sourceSystem      = latest.Source_System__c;
        dto.scoredAt          = latest.Scored_At__c;
        dto.priority          = derivePriority(latest.Score__c);
        return dto;
    }

    private static String derivePriority(Decimal score) {
        if (score == null)  { return 'Cold'; }
        if (score >= 75)    { return 'Hot';  }
        if (score >= 40)    { return 'Warm'; }
        return 'Cold';
    }
}
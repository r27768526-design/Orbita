package dev.study.orbit.diary;

import java.util.regex.Pattern;

// Match complete records, including records from older app versions.
final class TechnicalLog {
    private static final Pattern STAMP = Pattern.compile("[0-3][0-9]\\.[01][0-9] [0-2][0-9]:[0-5][0-9] · ");
    private static final Pattern EVENT = Pattern.compile(
        "Копии вложений удалены|Обновление остановлено|Проверка API|Открыт дневник|Сеть · код -[1-9][0-9]?"+
        "|sync(Complete|Partial) (API|Web)|syncError|authRequired|profileMismatch|timeout|invalidReply"+
        "|api(Tasks|Plan|ProfileOK|Unauthorized|Format|Timeout|Network|MarksOK|AnnualOK|Fallback|Unverified|PendingLimit)"+
        "|apiHTTP [1-5][0-9]{2}|apiElapsed ([0-9]{1,4}|[1-5][0-9]{4}|60000)");
    static boolean accepts(String line) {
        if(line==null || line.length()>512 || !STAMP.matcher(line).lookingAt())return false;
        if(EVENT.matcher(line.substring(14)).matches())return true;
        for(String event:line.substring(14).split(" · ",-1)){
            if(!EVENT.matcher(event).matches())return false;
        }
        return true;
    }
}

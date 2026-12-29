package dev.study.orbit.diary;
class TechnicalLogTest {
    public static void main(String[] args) {
        String prefix="01.01 10:20 · ";
        for(String s:new String[]{"apiHTTP 401 · apiProfileOK","syncComplete API","apiElapsed 60000","Сеть · код -2"})
            if(!TechnicalLog.accepts(prefix+s))throw new AssertionError(s);
        for(String s:new String[]{"apiHTTP 123456","apiTasks 7","apiProfileOK · PRIVATE","apiElapsed 60001","apiHTTP 200\nPRIVATE","https://example.invalid","Открыт дневник · "})
            if(TechnicalLog.accepts(prefix+s))throw new AssertionError(s);
        System.out.println("Technical log OK");
    }
}

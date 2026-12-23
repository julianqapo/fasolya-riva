// apps/staff-android/.../AlertWords.java — what the alerts say, in the staff app's four languages (AlertService). The two orders' words are the push
// sender's own (cloud/functions/push-sender/message.ts; scripts/android-app.test.ts compares them), so a tablet with this app and a
// phone with the web app say the same thing. Plain Java, no Android in it.
package com.fasolya.staff;

import java.util.Arrays;
import java.util.List;

final class AlertWords {
    static final List<String> LANGUAGES = Arrays.asList("en", "ar", "syr", "ku");

    //                                                en, ar, syr, ku
    static final String[] TAKEAWAY = {"Takeaway", "سفري", "ܠܒܪ", "بردن"};
    static final String[] DELIVERY = {"Delivery", "توصيل", "ܡܡܛܝܢܘܬܐ", "گەیاندن"};
    static final String[] ON_SITE = {"At a table", "على طاولة", "ܥܠ ܦܬܘܪܐ", "لەسەر مێز"};
    static final String[] NEW_ORDER = {"New online order", "طلب جديد من التطبيق", "ܛܠܒܐ ܚܕܬܐ ܡܢ ܬܘܠܦܢܐ", "داواکارییەکی نوێ لە ئەپەوە"};
    static final String[] DISHES = {"{n} dishes · answer within 30 minutes", "{n} أصناف · أجب خلال 30 دقيقة", "{n} ܡܐܟܘܠܬ̈ܐ · ܦܢܝ ܒܓܘ 30 ܩܛܝܢ̈ܐ",
        "{n} خواردن · لە ماوەی 30 خولەکدا وەڵام بدەرەوە"};
    static final String[] READY = {"Order ready", "طلب جاهز", "ܛܠܒܐ ܡܛܝܒ", "داواکاری ئامادەیە"};
    static final String[] READY_BODY = {"Bill #{bill} · {type} is ready.", "الفاتورة #{bill} · {type} جاهزة.", "ܦܬܩܐ #{bill} · {type} ܡܛܝܒܐ.", "پسوولەی #{bill} · {type} ئامادەیە."};
    /** The small permanent notice Android wants while the app stays connected, and what it says when it is not. */
    static final String[] ON = {"Rings for new orders", "يرنّ عند وصول طلب جديد", "ܡܘܕܥ ܥܠ ܛܠܒ̈ܐ ܚܕ̈ܬܐ", "بۆ داواکاری نوێ زەنگ لێدەدات"};
    static final String[] LOOKING = {"Looking for the shop PC…", "نبحث عن حاسوب المحل…", "ܒܥܝܢܢ ܚܫܘܒܬܐ ܕܚܢܘܬܐ…", "بەدوای کۆمپیوتەری دوکاندا دەگەڕێین…"};
    static final String[] ENDED = {"Log in again to hear new orders", "سجّل الدخول من جديد لتسمع الطلبات الجديدة", "ܥܘܠ ܬܘܒ ܕܬܫܡܥ ܛܠܒ̈ܐ ܚܕ̈ܬܐ", "دیسان بچۆ ژوورەوە بۆ ئەوەی داواکاری نوێ ببیستیت"};
    /** The two rows in Android's own settings of this app, where the sound can be changed. */
    static final String[] ORDERS_CHANNEL = {"New orders", "الطلبات الجديدة", "ܛܠܒ̈ܐ ܚܕ̈ܬܐ", "داواکاری نوێ"};
    static final String[] NOTICE_CHANNEL = {"Connected to the shop PC", "متصل بحاسوب المحل", "ܐܣܝܪ ܠܚܫܘܒܬܐ ܕܚܢܘܬܐ", "بەستراوە بە کۆمپیوتەری دوکان"};

    private AlertWords() { }

    static String in(String language, String[] words) { return words[Math.max(0, LANGUAGES.indexOf(language))]; }

    static String type(String language, String type) {
        return in(language, "delivery".equals(type) ? DELIVERY : "on_site".equals(type) ? ON_SITE : TAKEAWAY);
    }
    static String newOrder(String language, String type, int dishes) { return type(language, type) + " · " + in(language, DISHES).replace("{n}", String.valueOf(dishes)); }
    static String ready(String language, String type, long bill) { return in(language, READY_BODY).replace("{bill}", String.valueOf(bill)).replace("{type}", type(language, type)); }
}

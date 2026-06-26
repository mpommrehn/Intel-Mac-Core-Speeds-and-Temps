#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef const struct IOReportSubscription *IOReportSubscriptionRef;

extern CFDictionaryRef IOReportCopyAllChannels(uint64_t, uint64_t);
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
extern void IOReportMergeChannels(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
extern IOReportSubscriptionRef IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
extern CFDictionaryRef IOReportCreateSamples(IOReportSubscriptionRef, CFMutableDictionaryRef, CFTypeRef);
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
extern CFStringRef IOReportChannelGetGroup(CFDictionaryRef);
extern CFStringRef IOReportChannelGetSubGroup(CFDictionaryRef);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef);
extern int IOReportStateGetCount(CFDictionaryRef);
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int);
extern int64_t IOReportStateGetResidency(CFDictionaryRef, int);

static void print_cfstr(CFStringRef s) {
    if (!s) {
        printf("(null)");
        return;
    }
    char buf[256];
    if (CFStringGetCString(s, buf, sizeof(buf), kCFStringEncodingUTF8))
        printf("%s", buf);
    else
        printf("(?)");
}

static void dump_channels(CFDictionaryRef dict) {
    CFArrayRef channels = CFDictionaryGetValue(dict, CFSTR("IOReportChannels"));
    if (!channels) {
        printf("No IOReportChannels\n");
        return;
    }
    CFIndex n = CFArrayGetCount(channels);
    printf("Found %ld channels\n", n);
    for (CFIndex i = 0; i < n && i < 200; i++) {
        CFDictionaryRef item = CFArrayGetValueAtIndex(channels, i);
        printf("[%ld] group=", i);
        print_cfstr(IOReportChannelGetGroup(item));
        printf(" subgroup=");
        print_cfstr(IOReportChannelGetSubGroup(item));
        printf(" channel=");
        print_cfstr(IOReportChannelGetChannelName(item));
        printf(" unit=");
        print_cfstr(IOReportChannelGetUnitLabel(item));
        int sc = IOReportStateGetCount(item);
        if (sc > 0) {
            printf(" states=%d", sc);
            for (int j = 0; j < sc && j < 6; j++) {
                printf(" [%d]=", j);
                print_cfstr(IOReportStateGetNameForIndex(item, j));
            }
        }
        printf("\n");
    }
}

int main(void) {
    const char *groups[][2] = {
        {"CPU Stats", "CPU Core Performance States"},
        {"CPU Stats", NULL},
        {"Energy Model", NULL},
        {NULL, NULL},
    };

    for (int g = 0; groups[g][0]; g++) {
        CFStringRef grp = CFStringCreateWithCString(NULL, groups[g][0], kCFStringEncodingUTF8);
        CFStringRef sub = groups[g][1] ? CFStringCreateWithCString(NULL, groups[g][1], kCFStringEncodingUTF8) : NULL;
        CFDictionaryRef chan = IOReportCopyChannelsInGroup(grp, sub, 0, 0, 0);
        CFRelease(grp);
        if (sub)
            CFRelease(sub);
        if (!chan) {
            printf("No channels for %s / %s\n", groups[g][0], groups[g][1] ? groups[g][1] : "");
            continue;
        }
        printf("\n=== %s / %s ===\n", groups[g][0], groups[g][1] ? groups[g][1] : "(all)");
        dump_channels(chan);

        CFMutableDictionaryRef mchan = CFDictionaryCreateMutableCopy(NULL, 0, chan);
        CFMutableDictionaryRef subObj = NULL;
        IOReportSubscriptionRef subs = IOReportCreateSubscription(NULL, mchan, &subObj, 0, NULL);
        if (subs) {
            CFDictionaryRef s1 = IOReportCreateSamples(subs, mchan, NULL);
            usleep(200000);
            CFDictionaryRef s2 = IOReportCreateSamples(subs, mchan, NULL);
            CFDictionaryRef delta = IOReportCreateSamplesDelta(s1, s2, NULL);
            printf("\n--- delta sample ---\n");
            dump_channels(delta);
            CFRelease(s1);
            CFRelease(s2);
            CFRelease(delta);
            CFRelease(subs);
        }
        CFRelease(mchan);
        CFRelease(chan);
    }

    CFDictionaryRef all = IOReportCopyAllChannels(0, 0);
    if (all) {
        CFArrayRef channels = CFDictionaryGetValue(all, CFSTR("IOReportChannels"));
        CFIndex n = channels ? CFArrayGetCount(channels) : 0;
        printf("\n=== ALL CHANNELS count=%ld (CPU/freq related) ===\n", n);
        for (CFIndex i = 0; i < n; i++) {
            CFDictionaryRef item = CFArrayGetValueAtIndex(channels, i);
            CFStringRef grp = IOReportChannelGetGroup(item);
            CFStringRef sub = IOReportChannelGetSubGroup(item);
            CFStringRef ch = IOReportChannelGetChannelName(item);
            char gb[128] = {0}, sb[128] = {0}, cb[128] = {0};
            if (grp)
                CFStringGetCString(grp, gb, sizeof(gb), kCFStringEncodingUTF8);
            if (sub)
                CFStringGetCString(sub, sb, sizeof(sb), kCFStringEncodingUTF8);
            if (ch)
                CFStringGetCString(ch, cb, sizeof(cb), kCFStringEncodingUTF8);
            if (strstr(gb, "CPU") || strstr(sb, "CPU") || strstr(cb, "CPU") || strstr(gb, "freq") || strstr(sb, "freq") || strstr(cb, "MHz") || strstr(cb, "Core") || strstr(sb, "Performance")) {
                printf("group=%s subgroup=%s channel=%s states=%d\n", gb, sb, cb, IOReportStateGetCount(item));
            }
        }
        CFRelease(all);
    }
    return 0;
}
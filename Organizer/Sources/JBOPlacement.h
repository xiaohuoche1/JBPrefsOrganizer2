#ifndef JBO_PLACEMENT_H
#define JBO_PLACEMENT_H
#include <string.h>

/* No names, localized labels, UIKit or controller calls. Match only stable tokens. */
typedef enum { JBOUnknown, JBOAccount, JBONetwork } JBORole;
static inline JBORole JBORoleForToken(const char *token) {
    if (!token || !*token) return JBOUnknown;
    char k[96]; unsigned i=0;
    while (*token) {
        unsigned char c=(unsigned char)*token++;
        if (c=='_' || c=='-' || c=='.' || c==' ') continue;
        if (i+1>=sizeof(k) || c>=128) return JBOUnknown;
        k[i++]=(char)((c>='A' && c<='Z') ? c+('a'-'A') : c);
    }
    k[i]=0;
    if (!strcmp(k,"wifi") || !strcmp(k,"wlan") || !strcmp(k,"airplanemode") ||
        !strcmp(k,"airplane") || !strcmp(k,"airplanemodegroup") || !strcmp(k,"bluetooth") ||
        !strcmp(k,"psuiairplanemodecontroller")) return JBONetwork;
    if (!strncmp(k,"appleaccount",12) || !strncmp(k,"psuiappleaccount",16) ||
        !strncmp(k,"appleid",7) || !strncmp(k,"psuiappleid",11) ||
        !strcmp(k,"icloudaccount") || !strcmp(k,"appleprofile") ||
        !strcmp(k,"psuicloudaccountcell") || !strcmp(k,"psuisettingsprofilecell") ||
        !strcmp(k,"comappleappleaccount")) {
        if (strstr(k,"suggestion") || strstr(k,"followup") || strstr(k,"recommendation")) return JBOUnknown;
        return JBOAccount;
    }
    return JBOUnknown;
}

typedef struct {
    int group, first, previous, account, isAccountGroup, hasRows;
} JBOPlacement;
static inline JBOPlacement JBOPlacementStart(void) {
    JBOPlacement p={-1,-1,-1,-1,0,0}; return p;
}
/* Return true once the account row is located or we reach the network block. */
static inline int JBOPlacementStep(JBOPlacement *p, int isGroup, JBORole role) {
    if (isGroup || p->group<0) {
        if (p->hasRows) p->previous=p->group;
        ++p->group; p->hasRows=0; p->isAccountGroup=0;
    }
    if (role==JBONetwork) return 1;
    if (role==JBOAccount) p->isAccountGroup=1;
    if (isGroup) return 0;
    p->hasRows=1;
    if (p->first<0) p->first=p->group;
    if (p->isAccountGroup) { p->account=p->group; return 1; }
    return 0;
}
static inline int JBOPlacementSection(JBOPlacement p, int reachedNetwork) {
    if (p.account>=0) return p.account;
    /* -1: the network block is already first; append to any native table header. */
    if (reachedNetwork) return p.previous;
    return p.first>=0 ? p.first : 0;
}
#endif

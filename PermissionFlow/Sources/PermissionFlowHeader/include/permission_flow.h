#ifndef PERMISSION_FLOW_H
#define PERMISSION_FLOW_H

typedef enum {
    PERMISSION_FLOW_UNKNOWN = -1,
    PERMISSION_FLOW_MISSING = 0,
    PERMISSION_FLOW_CHOSEN_APPS_ONLY = 1,
    PERMISSION_FLOW_ALLOWED = 2
} permission_flow_state_t;

typedef void (*permission_flow_change_t)(void *context);

char *permission_flow_prepare(const char *content, permission_flow_change_t on_change, void *context);
void permission_flow_show(void);
void permission_flow_close(void);
int permission_flow_state(const char *permission);

#endif

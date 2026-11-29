#ifndef ZIGCALC_IOCTL_H
#define ZIGCALC_IOCTL_H

#include <linux/ioctl.h>
#include <linux/types.h>

struct zigcalc_req {
	__s32 a;
	__s32 b;
	__s32 resultado;
};

#define ZIGCALC_MAGIC 'z'

#define ZIGCALC_SOMA _IOWR(ZIGCALC_MAGIC, 1, struct zigcalc_req)
#define ZIGCALC_SUB _IOWR(ZIGCALC_MAGIC, 2, struct zigcalc_req)
#define ZIGCALC_MULT _IOWR(ZIGCALC_MAGIC, 3, struct zigcalc_req)
#define ZIGCALC_DIV _IOWR(ZIGCALC_MAGIC, 4, struct zigcalc_req)

#endif

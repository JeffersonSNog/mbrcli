#include <linux/module.h>
#include <linux/miscdevice.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/atomic.h>
#include <linux/sched.h>
#include "zigcalc_ioctl.h"

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Jefferson Santana, Lucas de Pinho, João Pedro Ferreira Rocha");
MODULE_DESCRIPTION("Calculadora em Zig acessada por ioctl em /dev/zigcalc");

int zigcalc_executar(unsigned int nr, struct zigcalc_req *req);

static atomic64_t zigcalc_requisicoes = ATOMIC64_INIT(0);

static long zigcalc_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct zigcalc_req req;
	void __user *uarg = (void __user *)arg;
	int ret;

	if (_IOC_TYPE(cmd) != ZIGCALC_MAGIC ||
	    _IOC_DIR(cmd) != (_IOC_READ | _IOC_WRITE) ||
	    _IOC_SIZE(cmd) != sizeof(req)) {
		pr_info_ratelimited("zigcalc: pid %d comando 0x%x desconhecido\n",
				    task_pid_nr(current), cmd);
		return -ENOTTY;
	}

	if (copy_from_user(&req, uarg, sizeof(req))) {
		pr_info_ratelimited("zigcalc: pid %d ponteiro inválido %px\n",
				    task_pid_nr(current), uarg);
		return -EFAULT;
	}

	ret = zigcalc_executar(_IOC_NR(cmd), &req);
	atomic64_inc(&zigcalc_requisicoes);

	if (ret) {
		pr_info_ratelimited("zigcalc: pid %d op %u a=%d b=%d erro %d\n",
				    task_pid_nr(current), _IOC_NR(cmd), req.a, req.b, ret);
		return ret;
	}

	if (copy_to_user(uarg, &req, sizeof(req)))
		return -EFAULT;

	pr_info_ratelimited("zigcalc: pid %d op %u a=%d b=%d resultado=%d\n",
			    task_pid_nr(current), _IOC_NR(cmd), req.a, req.b, req.resultado);
	return 0;
}

static const struct file_operations zigcalc_fops = {
	.owner = THIS_MODULE,
	.unlocked_ioctl = zigcalc_ioctl,
	.compat_ioctl = compat_ptr_ioctl,
};

static struct miscdevice zigcalc_dev = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "zigcalc",
	.fops = &zigcalc_fops,
	.mode = 0666,
};

static int __init zigcalc_init(void)
{
	int ret = misc_register(&zigcalc_dev);

	if (ret) {
		pr_err("zigcalc: falha ao registrar o dispositivo (%d)\n", ret);
		return ret;
	}
	pr_info("zigcalc: carregado, /dev/zigcalc com major %d e minor %d\n",
		MISC_MAJOR, zigcalc_dev.minor);
	return 0;
}

static void __exit zigcalc_exit(void)
{
	misc_deregister(&zigcalc_dev);
	pr_info("zigcalc: descarregado após %lld requisições\n",
		(long long)atomic64_read(&zigcalc_requisicoes));
}

module_init(zigcalc_init);
module_exit(zigcalc_exit);

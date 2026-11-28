LC_ALL=C awk 'function readcpu(    i,line,f){getline line < "/proc/stat"; close("/proc/stat"); split(line,f); total=0; for(i=2;i<=9;i++) total+=f[i]; idle=f[5]+f[6]} BEGIN {readcpu(); t=total; d=idle; system("sleep 1"); readcpu(); if(total>t) printf "NR_CPU %.1f\n",100*(1-(idle-d)/(total-t))}'
if command -v mthreads-gmi >/dev/null 2>&1; then LC_ALL=C timeout 8s mthreads-gmi 2>/dev/null | sed '/^Processes:/,$d'; fi
printf '\n%s%s\n' NR_ SAMPLED

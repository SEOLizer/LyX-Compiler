# tools/ifc_senken_std.awk (#4131) -- oeffentliche std-Funktionen, deren Rumpf
# (auch ueber Aufrufe in derselben oder einer importierten Unit) schreibt oder
# sendet. Ausgabe je Zeile: "<unit> <funktion>". Aufruf mit ALLEN std-Dateien:
#   awk -f tools/ifc_senken_std.awk $(find std -name '*.lyx' | sort) | sort
# Nicht erfasst: panic und Klassenmethoden.
BEGIN{n=split("EPrintBool EPrintFloat Inspect trace trace_int trace_str Print PrintStr PrintStrLn PrintLn Println PrintInt Printf PrintFloat PrintChar PrintF64 PrintBool EPrint EPrintStr EPrintStrLn EPrintInt EPrintLn sys_connect sys_bind sys_setsockopt write write_raw sys_write sys_writev sys_pwrite64 sys_send sys_sendto sys_sendmsg sys_sendmmsg sys_sendfile sys_msgsnd sys_mq_timedsend sys_execve FileWriteAll rename sys_rename symlink mkdir sys_mkdir rmdir unlink sys_unlink chmod chown truncate sys_truncate sys_setxattr",a," "); for(i in a)B[a[i]]=1}
FNR==1{cur=""; u=FILENAME; sub(/\.lyx$/,"",u); gsub(/\//,".",u); IMP[u" "u]=1}
{l=$0; gsub(/"([^"\\]|\\.)*"/,"\"\"",l); sub(/\/\/.*/,"",l)}
l ~ /^import [A-Za-z_0-9.]+/ {z=l; sub(/^import /,"",z); sub(/[^A-Za-z_0-9.].*/,"",z); IMP[u" "z]=1}
l ~ /^(pub )?(extern )?fn [A-Za-z_0-9]+/ {cur=l; p=(l~/^pub /); ex=(l~/extern /); sub(/^(pub )?(extern )?fn /,"",cur); sub(/[^A-Za-z_0-9].*/,"",cur); D[u" "cur]=1; if(p)P[u" "cur]=1; if(ex){S[u" "cur]=1; cur=""; next}; if(!sub(/^[^)]*\)/,"",l))l=""}
cur!="" { while(match(l,/[A-Za-z_][A-Za-z_0-9]*[ \t]*\(/)){c=substr(l,RSTART,RLENGTH-1); sub(/[ \t]+$/,"",c); l=substr(l,RSTART+RLENGTH); if(B[c]) S[u" "cur]=1; else E[u" "cur" "c]=1} }
END{for(i in IMP){split(i,x," "); IL[x[1]]=IL[x[1]]" "x[2]}
 for(e in E){split(e,x," "); n=split(IL[x[1]],m," "); if(D[x[1]" "x[3]]){G[x[1]" "x[2]" "x[1]" "x[3]]=1; continue} for(i=1;i<=n;i++) if(P[m[i]" "x[3]]) G[x[1]" "x[2]" "m[i]" "x[3]]=1}
 do{ch=0; for(g in G){split(g,x," "); if(S[x[3]" "x[4]] && !S[x[1]" "x[2]]){S[x[1]" "x[2]]=1; ch=1}}}while(ch)
 for(f in P) if(S[f]) print f}

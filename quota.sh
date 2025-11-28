#!/bin/bash

HOME_DISK=""
HOME_PART="/home"

DATA_DISK=""
DATA_PART="/data"

FSTYPE="ext4"

SOFT_HOME="20480"
HARD_HOME="40960"

SOFT_DATA=""
HARD_DATA=""

get_user () {
    for user in $(awk -F: '$3 > 999 && $3 < 1050 {print $1}' /etc/passwd); do
        echo $user
    done
}

check_FSType () {
    fs_type=$(lsblk -f | grep "$1" | awk '{print $2}')
    if [ "$fs_type" = "" ]; then
        echo 1
    else
        if [ "$fs_type" = "$FSTYPE" ]; then
            echo 0
        else
            echo 2
        fi
    fi
}

write_FSTAB () {
    fstab="/etc/fstab"

    partition=$1

    if [ "$partition" = "$HOME_PART" ]; then
        config_home="$HOME_DISK $HOME_PART $FSTYPE defaults,usrquota,grpquota 0 2"
        sudo echo "$config_home" >> $fstab
    elif [ "$partition" = "$DATA_PART" ]; then
        config_data="$DATA_DISK $DATA_PART $FSTYPE defaults,usrquota,grpquota 0 2"
        sudo echo "$config_data" >> $fstab
    fi
}

mount_part () {

    partition=$1

    if [ "$partition" = "$HOME_PART" ]; then
        sudo mount -o remount $HOME_PART
    elif [ "$partition" = "$DATA_PART" ]; then
        sudo mount -o remount $DATA_PART
    fi
}

create_quota_file () {

    partition=$1

    if [ "$partition" = "$HOME_PART" ]; then
        sudo quotacheck -cugm $HOME_PART
    elif [ "$partition" = "$DATA_PART" ]; then
        sudo quotacheck -cugm $DATA_PART
    fi
}

set_users_quota () {

    partition=$1
    users=`get_user`

    echo $users
    
    if [ "$partition" = "$HOME_PART" ]; then
        for user in $users; do
            sudo setquota -u "$user" "$SOFT_HOME" "$HARD_HOME" 0 0 "$HOME_PART"
        done
    elif [ "$partition" = "$DATA_PART" ]; then
        for user in $users; do
            sudo setquota -u "$user" "$SOFT_DATA" "$HARD_DATA" 0 0 "$DATA_PART"
        done
    fi
}

rapport () {

    partition=$1
    users=`get_user`
	
    periode_de_grace_bloc=$(sudo repquota $partition | grep -o "bloc : [0-9]" | cut -d" " -f3)
	periode_de_grace_inode=$(sudo repquota $partition | grep -o "inode : [0-9]" | cut -d" " -f3)
	repquota_output=$(sudo repquota $partition | awk 'NR > 6 {print $0}')

    
    for user in $users; do
        echo "Utilisateur : $user"

		line=$(echo "$repquota_output" | grep "$user")
		used=$(echo "$line" | awk '{print $3}')
		soft=$(echo "$line" | awk '{print $4}')
		hard=$(echo "$line" | awk '{print $5}')

        restant=$((hard - used))
        restant_avant_expiration=$((soft - used))
        if [ $restant_avant_expiration -lt 0 ]; then
            $restant_avant_expiration = 0
        fi
        
		if [ -f "date.txt" ];then
			DATE_EXECUTION=$(cat date.txt | head -n1)
		else
			DATE_EXECUTION=$(date '+%Y-%m-%d')
			echo "$DATE_EXECUTION" >> date.txt
		fi

		expiration=$(date -d "$DATE_EXECUTION + $periode_de_grace_bloc days" '+%Y-%m-%d') 
		today=$(date '+%Y-%m-%d')

		expiration_tmps=$(date -d "$expiration" '+%s')
		today_tmps=$(date -d "$today" '+%s')

        temps_restant_tmps=$((expiration_tmps - today_tmps))
        temps_restant=$((temps_restant_tmps / 86400))

        echo "  -  Limite souple : $soft bloc(s)"
        echo "  -  Limite stricte : $hard bloc(s)"
        echo "  -  Utilisee : $used bloc(s)"
        echo "  -  Restant : $restant bloc(s)"
        echo "  -  Restant avant expiration : $restant_avant_expiration bloc(s)"
        echo "  -  Delai de grace : $periode_de_grace_bloc jour(s)"
        echo "  -  Date d'expiration : $expiration jour(s)"
        echo "  -  Temps restants : $temps_restant jour(s)"

		if [ $used -gt $soft ] && [ $today_tmps -gt $expiration_tmps ]; then
			echo "  -  Utilisation de la memoire et Delai de grace depasses!"
		elif [ $today_tmps -lt $expiration_tmps ]; then
			echo "  -  Delai de grace pas encore depasse."
		fi

		echo ""
	done
}

each_part () {

    partition=$1

    sudo repquota $partition > temp.txt 2> /dev/null
    if [ $? -eq 1 ]; then
        fs_type_home=`checkFSType $partition`
        if [ "$fs_type_home" = "1" ]; then
            echo "Aucune partition $partition trouvee!"
            exit
        elif [ "$fs_type_home" = "2" ]; then
            echo "Le type du systeme de fichier $partition est invalide!"
            exit
        elif [ "$fs_type_home" = "0" ]; then
            echo "ok"
        fi

        write_FSTAB $partition
        mount_part $partition
        create_quota_file $partition
        set_users_quota $partition
    else
        rapport $partition
    fi
}

main () {
    each_part $HOME_PART 2> /dev/null
    each_part $DATA_PART 2> /dev/null
}

main



;*********************************************
;	mfat32.asm
;		In real mode reads a file from modified-FAT32
;*********************************************

%ifndef __MFAT32__
%define __MFAT32__


bits 16

;%define FAT32_DBG_LOAD

%ifdef FAT32_DBG_LOAD
	%include "util16.asm"
	%include "stdio16.asm"
%endif


; IN: DL(drivenumber), EAX(LBABegin)
fat32_init:
			mov [fat32_drivenum], dl
			mov [fat32_partition_lba_begin], eax

			mov DWORD [fat32_curr_sector_num], -1

			; get data from VBR 
			mov ax, 0x07C0
			mov es, ax 
			mov di, 0
			mov ax, [es:di+0x0B]
			mov [fat32_bpbBytesPerSector], ax 
			mov al, [es:di+0x0D]
			mov [fat32_bpbSectorsPerCluster], al 
			mov ax, [es:di+0x0E]
			mov [fat32_bpbReservedSectors], ax 
			mov al, [es:di+0x10]
			mov [fat32_bpbNumberOfFATs], al	
			mov eax, [es:di+0x24]
			mov [fat32_bpbSectorsPerFat], eax 
			mov eax, [es:di+0x2C]
			mov [fat32_bpbRootDirCluster], eax  

			; calc fat_begin_lba and cluster_begin_lba
			mov ecx, [fat32_partition_lba_begin]
			movzx ebx, WORD [fat32_bpbReservedSectors]
			add ecx, ebx
			mov [fat32_fat_begin_lba], ecx
;			xor eax, eax
			movzx eax, BYTE [fat32_bpbNumberOfFATs]
			mov ebx, [fat32_bpbSectorsPerFat]
			mul ebx
			add ecx, eax
			mov [fat32_cluster_begin_lba], ecx
				; root_dir_lba
			mov ebx, [fat32_bpbRootDirCluster]
			call fat32_cluster2lba
			mov [fat32_root_dir_lba], eax
				; dir_entries_per_cluster_num
			movzx eax, BYTE [fat32_bpbSectorsPerCluster]
			shl	eax, 4										; *16, (512/32=16 (number of dir-entries per sector))
			mov [fat32_dir_entries_per_cluster_num], eax

			ret


; IN: BX(filename), ES:DI(memaddr)
; OUT: ECX(size of file in bytes)
fat32_readfile:
			mov DWORD [fat32_curr_sector_num], -1
			mov DWORD [fat32_filesize], 0
			mov [fat32_memaddr_seg], es
			mov [fat32_memaddr_offs], di
			push ds
			pop es
			; copy filename
			xor ecx, ecx
			mov cl, [bx]	
			inc ecx
			mov si, bx
			mov di, fat32_fname
			rep movsb
			; read root directory
			mov eax, [fat32_bpbRootDirCluster]
			mov [fat32_cluster_num], eax
			mov eax, [fat32_root_dir_lba]
.Read		movzx cx, BYTE [fat32_bpbSectorsPerCluster]
			mov bx, [fat32_memaddr_seg]						; we read the directory-cluster to FILE_BUFF too
			mov di, [fat32_memaddr_offs]
			call fat32_readsectors
%ifdef FAT32_DBG_LOAD
		pusha
		push es
		call stdio16_new_line
		mov ax, [fat32_memaddr_seg]	
		mov es, ax
		mov di, [fat32_memaddr_offs]
;		mov cx, 32
		mov cx, 16
		call util16_mem_dump
		call stdio16_new_line
;		call util16_wait_key
		pop es
		popa
%endif
			mov ax, [fat32_memaddr_seg]					; we read the directory-cluster to FILE_BUFF too
			mov es, ax
			mov di, [fat32_memaddr_offs]
.GetEntry	cmp BYTE [es:di], 0								; end of dir-entries?
			jz	.Back
			cmp BYTE [es:di], FAT32_DELETED_ENTRY
			jz	.Inc
			; check entry
			xor ax, ax
			mov al, [es:di+FAT32_DEATTRIB] 
			bt	ax, FAT32_ATTRIB_DIRECTORY						; is it a directory?
			jc	.Inc
%ifdef FAT32_DBG_LOAD
		pusha
		call stdio16_new_line
		mov cx, 0
		mov cl, [fat32_fname]
		mov si, fat32_fname+1
		call stdio16_put_chs	; DS:SI chars, CX number
		mov al, 32				; space
		call stdio16_put_ch
		push ds
		push es
		pop ds
		mov si, di	
		mov cx, 0
		mov cl, [si]
		inc si
		call stdio16_put_chs
		pop ds
		call util16_wait_key
		call stdio16_new_line
		popa
%endif
			; compare strings 
			mov cx, 0
			mov cl, [fat32_fname]
			cmp cl, [es:di]
			jnz .Inc
			mov si, fat32_fname 
			call fat32_strcmp		; AX, CX
			cmp ax, 0
			jnz	.Inc
			mov ebx, [es:di+FAT32_DECLUSNUM]
			mov eax, [es:di+FAT32_DESIZE]
			mov [fat32_filesize], eax
			; Note: we don't check here if the size of the file is zero (clusternum=0; filesize=0)
			; read file from its cluster
				; read cluster, then from FAT the next ones
.NextClus	mov [fat32_cluster_num], ebx
			call fat32_cluster2lba		; fills EAX
			movzx cx, BYTE [fat32_bpbSectorsPerCluster]
			mov bx, [fat32_memaddr_seg]
			mov di, [fat32_memaddr_offs]
			call fat32_readsectors
			mov	ax, [fat32_bpbBytesPerSector]	
			movzx bx, BYTE [fat32_bpbSectorsPerCluster]
			mul bx
			call fat32_incmemaddr
			call fat32_get_next_cluster		; ES, DS
			cmp ebx, FAT32_END_OF_CLUSTER_MARKER
			jnc	.Back
			jmp .NextClus
.Inc		add di, FAT32_DIR_ENTRY_LEN	
			xor ebx, ebx
			mov bx, di
			shr	ebx, 5										; /32
			cmp ebx, [fat32_dir_entries_per_cluster_num]
			jnz	.GetEntry
			call fat32_get_next_cluster		; ES, DS
			cmp ebx, FAT32_END_OF_CLUSTER_MARKER
			jnc	.Back
			mov [fat32_cluster_num], ebx
			call fat32_cluster2lba
			jmp .Read
.Back		mov ecx, [fat32_filesize]
			ret


; IN: AX(value)
;	handles overflow (segment:offset)
;	add offset to segment to avoid overflow (segment*16+offset and zero to offset) 
;	Example(overflow): 
;		07E0:F000 + 10F3 (i.e. AX=10F3)
;		7E00+F000 = 16E00
;		16E00+10F3 = 17EF3
;		17EF:0003 !?
fat32_incmemaddr:
			pushad
			movzx ebx, WORD [fat32_memaddr_seg]
			mov di, [fat32_memaddr_offs]
			add di, ax
			mov dx, [fat32_memaddr_offs]
			mov cx, 0xFFFF
			sub cx, dx
			inc cx
			cmp ax, cx
			jc	.Ok									; jump if unsigned less
			; overflow
			movzx edi, WORD [fat32_memaddr_offs]
			shl	ebx, 4	
			add ebx, edi
			mov edi, ebx
			and edi, 0x0000000F
			add di, ax
			shr ebx, 4
.Ok			mov [fat32_memaddr_seg], bx
			mov [fat32_memaddr_offs], di
			popad
			ret


; IN: EBX(clusternum)
; OUT: EAX
fat32_cluster2lba:
			push ebx
			push edx
			sub ebx, 2
			xor eax, eax
			mov al, [fat32_bpbSectorsPerCluster]
			mul ebx
			add eax, [fat32_cluster_begin_lba]
			pop edx
			pop ebx
			ret


; IN:
; OUT: EBX(clusternum)
fat32_get_next_cluster:
			mov eax, [fat32_cluster_num]
			mov esi, eax
			and esi, FAT32_OFFSET_WITHIN_SECTOR_MASK		; lower 7 bits is the offset within the sector
			shl esi, 2										; the offset is in dwords
			shr eax, 7										; EAX: sectornumber in FAT
			cmp eax, [fat32_curr_sector_num]				; Sector already in memory? If yes don't read.
			je	.Check
			mov [fat32_curr_sector_num], eax
			add eax, [fat32_fat_begin_lba]
			; read 1 sector from FAT
			mov cx, 1
			mov bx, FAT32_SECTOR_BUFF_SEG
			mov di, 0
			call fat32_readsectors
.Check		mov ax, FAT32_SECTOR_BUFF_SEG
			mov es, ax
			mov di, si
			mov ebx, [es:di]
			ret


;************************************************
; Reads a series of sectors
; IN: 	EAX (Starting sector)
;		CX (Number of sectors to read)
;		BX:DI (Buffer to read to)
;************************************************
fat32_readsectors:
			pusha
			mov bp, 0x0005						; max. 5 retries
.Again		mov dl, [fat32_drivenum]
			mov BYTE [fat32_buff], 0x10			; size of this structure (1 byte)
			mov BYTE [fat32_buff+1], 0			; always zero (1 byte)
			mov WORD [fat32_buff+2], cx			; number of sectors to read (2 bytes)
			mov WORD [fat32_buff+4], di			; segment:offset ptr to memory to read to (4 bytes) 
			mov WORD [fat32_buff+6], bx 
			mov DWORD [fat32_buff+8], eax		; read from sector (8 bytes)
			mov DWORD [fat32_buff+12], 0 
			mov ah, 0x42
			mov si, fat32_buff 
			int 0x13
			jnc	.Ok
			dec bp
			jnz	.Again
			mov si, fat32_msgErrReadSector
			call fat32_print
		jmp $
			int 0x18
.Ok			mov si, fat32_msgProgress
 			call fat32_print
			popa
			ret


;*************************************************;
; strcmp  (case sensitive) 
;	DS:SI: addr of string1; In
;	ES:DI: addr of string2; In
;	CX: length; In
;	AX: <0 if s1 < s2; 0 if s1 == s2; >0 if s1 > s2 ; Out
;	skips chars in DS:SI that are > 126 ( greater then ASCII of '~' )
;*************************************************;
fat32_strcmp:
			push bx
			push dx
			xor ax, ax
			xor bx, bx
.Next		mov al, BYTE [ds:si+1+bx]
			mov dl, BYTE [es:di+1+bx]
			cmp al, dl
			jnz	.Sub
.Inc		inc bx
			cmp bx, cx
			je	.Sub
			jmp .Next
.Sub		sub al, dl
.Back		pop dx
			pop bx
			ret


; IN: DS:SI (0 terminated string)
fat32_print:
			pusha
.Next		lodsb	
			or	al, al	
			jz .Back	
			mov	ah, 0x0E
			int	0x10
			jmp	.Next	
.Back		popa
			ret		


FAT32_SECTOR_BUFF_SEG			equ	0x0810
FAT32_OFFSET_WITHIN_SECTOR_MASK	equ	0x0000007F			; lower 7 bits is the offset within sector in the FAT
FAT32_END_OF_CLUSTER_MARKER		equ 0xFFFFFFFF	
FAT32_DELETED_ENTRY				equ	0xE5

FAT32_DIR_ENTRY_LEN	equ 32	; bytes

; Entry 
FAT32_DENAME		equ	0
FAT32_DEATTRIB		equ	17
FAT32_DEDATECR		equ	18
FAT32_DEDATELAST	equ	20
FAT32_DEDATEWR		equ	22
FAT32_DECLUSNUM		equ	24
FAT32_DESIZE		equ	28

; Attribs
FAT32_ATTRIB_READONLY	equ	0	; bit0
FAT32_ATTRIB_HIDDEN		equ	1
FAT32_ATTRIB_SYSTEM		equ	2
FAT32_ATTRIB_VOLUMEID	equ	3
FAT32_ATTRIB_DIRECTORY	equ	4
FAT32_ATTRIB_ARCHIVE	equ	5

fat32_drivenum				db 0		; the drive we booted from
fat32_partition_lba_begin	dd 0

;	fat_begin_lba(DWORD)			= Partition_LBA_begin + Number_Of_Reserved_Sectors
;	cluster_begin_lba(DWORD)		= Partition_LBA_begin + Number_Of_Reserved_Sectors + (Number_Of_FATs * Sectors_Per_FAT)
;	sectors_per_cluster(BYTE)		= Sectors Per Cluster
;	root_dir_first_cluster(DWORD)	= Root Dir First Cluster
fat32_bpbBytesPerSector		dw 0 
fat32_bpbSectorsPerCluster	db 0 
fat32_bpbReservedSectors	dw 0
fat32_bpbNumberOfFATs		db 0
fat32_bpbSectorsPerFat		dd 0 
fat32_bpbRootDirCluster		dd 0 
fat32_fat_begin_lba			dd 0
fat32_cluster_begin_lba		dd 0
fat32_root_dir_lba			dd 0
;lba_addr = cluster_begin_lba + (cluster_number - 2) * sectors_per_clusters (See usbfat32.asm for more details)
fat32_dir_entries_per_cluster_num	dd	0

fat32_cluster_num		dd 0
fat32_curr_sector_num	dd -1

fat32_fname			times 17 db 0
fat32_filesize		dd 0
fat32_memaddr_seg	dw 0
fat32_memaddr_offs	dw 0

fat32_buff 	times 16 db 0

fat32_msgProgress		db ".", 0
fat32_msgErrReadSector	db "Error reading sector", 0x0D, 0x0A, 0


%endif


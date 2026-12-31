# Облака и дальние хребты для sky.gdshader. python3 sky.py <небо 4K .hdr> <папка для сырья>; потом godot --headless -s pack.gd
import subprocess,sys,numpy as np
# Хребты: высота в градусах по азимуту, четыре слоя от дальнего к ближнему
rng=np.random.default_rng(7); N=4096; f=np.fft.rfftfreq(N,1/N)
out=[]
for mean,amp,f0,p in [(5.3,.95,5,1.45),(3.7,.85,7,1.42),(2.2,.65,9,1.42),(.95,.3,12,1.5)]:
	s=np.where(f>0,1/(1+(f/f0)**2)**(p/2),0)*np.exp(1j*rng.uniform(0,2*np.pi,f.size)); s[1:3]*=.7
	n=np.fft.irfft(s,N); n/=n.std()
	# гребни острее впадин
	n=np.where(n>0,n,n*.8); out.append(np.maximum(mean+amp*n,.2))
np.stack(out,-1).astype("<f2").tofile(sys.argv[2]+"/ridges.raw")
if sys.argv[1]!="-": # «-» — только хребты
	W,H=4096,2048
	raw=subprocess.run(["ffmpeg","-v","error","-i",sys.argv[1],"-f","rawvideo","-pix_fmt","gbrpf32le","-"],capture_output=True).stdout
	g,b,r=np.frombuffer(raw,"<f4").reshape(3,H,W)
	l=np.log(np.maximum(.2126*r+.7152*g+.0722*b,1e-4))[:H//2] # верхняя половина: 0 — зенит, низ — горизонт
	def blur(a,sx,sy):
		# по горизонтали панорама замкнута, по вертикали — зеркало
		n=a.shape[0]; m=np.r_[a,a[::-1]]
		fy=np.fft.fftfreq(2*n)[:,None]; fx=np.fft.rfftfreq(a.shape[1])[None]
		k=np.exp(-2*np.pi**2*((fx*sx)**2+(fy*sy)**2))
		return np.fft.irfft2(np.fft.rfft2(m)*k,s=m.shape)[:n]
	# Земля и кусты на горизонте: ниже 4,5° тянем нижнюю строку неба
	cut=int(H/2*(1-4.5/90)); l[cut:]=l[cut-6:cut].mean(0)
	l=blur(l,.8,.8)
	d=l-blur(l,300,170) # без общего хода яркости: его задаёт шейдер
	d/=np.sqrt(blur(d*d,420,260)+.012)
	e=l-blur(l,70,34); e/=np.sqrt(blur(e*e,160,80)+.004) # мелкий рисунок, чтобы светлые места не были гладкими
	d=d+.42*e
	lo,hi=np.percentile(d,[1,99]); t=np.clip((d-lo)/(hi-lo),-.1,1.15)
	t.astype("<f2").tofile(sys.argv[2]+"/clouds.raw")
	v=(np.clip(t,0,1)*255).astype(np.uint8); open(sys.argv[2]+"/v.pgm","wb").write(b"P5 %d %d 255\n"%(W,H//2)+v.tobytes())
